#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "open3"
require "tmpdir"
require "yaml"

class InfluxdbUpdateTest < Minitest::Test
  SCRIPT = File.expand_path("../scripts/influxdb-update.rb", __dir__)
  NOW = "2026-12-10T12:00:00Z"
  OLD = "2026-12-01T00:00:00Z"
  FRESH = "2026-12-10T06:00:00Z"
  ARCHES = %w[amd64 arm64].freeze
  CHANGELOG = "# Changelog\n\n## 1.1.0\n\n- Earlier entry.\n"

  def dockerfile(core: "3.12.3", enterprise: core)
    <<~DOCKERFILE
      # hadolint ignore=DL3006
      FROM influxdb:#{core}-core AS core

      # hadolint ignore=DL3006
      FROM influxdb:#{enterprise}-enterprise AS enterprise
    DOCKERFILE
  end

  def config(version: "1.1.0")
    "name: InfluxDB 3\nversion: #{version}\nslug: influxdb\n"
  end

  def tag(name, pushed: OLD, arches: ARCHES)
    { "name" => name, "last_updated" => pushed, "images" => arches.map { |a| { "architecture" => a, "os" => "linux" } } }
  end

  def both(version, **options)
    [tag("#{version}-core", **options), tag("#{version}-enterprise", **options)]
  end

  def run_update(tags, dockerfile: self.dockerfile, config: self.config, write: false)
    Dir.mktmpdir do |dir|
      paths = { dockerfile: File.join(dir, "Dockerfile"), config: File.join(dir, "config.yaml"),
                changelog: File.join(dir, "CHANGELOG.md"), tags: File.join(dir, "tags.json"),
                output: File.join(dir, "output") }
      File.write(paths[:dockerfile], dockerfile)
      File.write(paths[:config], config)
      File.write(paths[:changelog], CHANGELOG)
      File.write(paths[:tags], JSON.generate(tags))
      args = ["--dockerfile", paths[:dockerfile], "--config", paths[:config], "--changelog", paths[:changelog],
              "--tags", paths[:tags], "--now", NOW, "--github-output", paths[:output]]
      args << "--write" if write
      _, stderr, status = Open3.capture3("ruby", SCRIPT, *args)
      output = File.exist?(paths[:output]) ? File.read(paths[:output]).lines.map { |l| l.chomp.split("=", 2) }.to_h : {}
      return { status: status, stderr: stderr, output: output, dockerfile: File.read(paths[:dockerfile]),
               config: File.read(paths[:config]), changelog: File.read(paths[:changelog]) }
    end
  end

  def test_patch_release_bumps_addon_patch
    result = run_update(both("3.12.3") + both("3.12.4"))
    assert result[:status].success?, result[:stderr]
    assert_equal({ "updated" => "true", "current" => "3.12.3", "target" => "3.12.4",
                   "bump" => "patch", "addon_version" => "1.1.1" }, result[:output])
  end

  def test_minor_release_bumps_addon_minor
    result = run_update(both("3.12.4") + both("3.13.0"))
    assert result[:status].success?, result[:stderr]
    assert_equal "3.13.0", result[:output]["target"]
    assert_equal "minor", result[:output]["bump"]
    assert_equal "1.2.0", result[:output]["addon_version"]
  end

  def test_picks_newest_eligible_release
    result = run_update(both("3.12.4") + both("3.12.10") + both("3.12.9"))
    assert_equal "3.12.10", result[:output]["target"]
  end

  def test_skips_release_missing_enterprise
    result = run_update(both("3.12.4") + [tag("3.12.5-core")])
    assert_equal "3.12.4", result[:output]["target"]
  end

  def test_skips_release_missing_arm64
    result = run_update(both("3.12.4") + [tag("3.12.5-core"), tag("3.12.5-enterprise", arches: %w[amd64])])
    assert_equal "3.12.4", result[:output]["target"]
  end

  def test_skips_release_pushed_within_cooldown
    result = run_update(both("3.12.4") + [tag("3.12.5-core"), tag("3.12.5-enterprise", pushed: FRESH)])
    assert_equal "3.12.4", result[:output]["target"]
  end

  def test_ignores_new_major_and_reports_it
    result = run_update(both("4.0.0"))
    assert result[:status].success?, result[:stderr]
    assert_equal "false", result[:output]["updated"]
    assert_equal "4.0.0", result[:output]["major_available"]
  end

  def test_no_update_when_current_is_newest
    result = run_update(both("3.12.3") + both("3.12.2"))
    assert result[:status].success?, result[:stderr]
    assert_equal({ "updated" => "false", "current" => "3.12.3" }, result[:output])
  end

  def test_ignores_non_release_tags
    result = run_update(both("3.12.3") + [tag("3.13.0-rc1-core"), tag("3.13.0-rc1-enterprise"), tag("3.13-core"), tag("latest")])
    assert_equal "false", result[:output]["updated"]
  end

  def test_mismatched_editions_in_dockerfile_fail
    result = run_update(both("3.12.4"), dockerfile: dockerfile(core: "3.12.3", enterprise: "3.12.2"))
    refute result[:status].success?
    assert_match(/core.*enterprise/i, result[:stderr])
  end

  def test_write_updates_both_images_and_addon_version
    result = run_update(both("3.12.4"), write: true)
    assert result[:status].success?, result[:stderr]
    assert_equal dockerfile(core: "3.12.4"), result[:dockerfile]
    assert_equal config(version: "1.1.1"), result[:config]
  end

  def test_without_write_files_are_untouched
    result = run_update(both("3.12.4"))
    assert_equal dockerfile, result[:dockerfile]
    assert_equal config, result[:config]
    assert_equal CHANGELOG, result[:changelog]
  end

  def test_write_adds_patch_changelog_entry_above_earlier_entries
    result = run_update(both("3.12.4"), write: true)
    assert_match(/\A# Changelog\n\n## 1\.1\.1\n\n- Bump InfluxDB 3 Core and Enterprise to 3\.12\.4\b.*\n\n## 1\.1\.0\n/m, result[:changelog])
    refute_match(/Back up/, result[:changelog].split("## 1.1.0").first)
  end

  def test_write_adds_backup_warning_for_minor_release
    result = run_update(both("3.13.0"), write: true)
    entry = result[:changelog].split("## 1.1.0").first
    assert_match(/## 1\.2\.0/, entry)
    assert_match(/Back up before updating/, entry)
  end

  def workflow(name)
    YAML.safe_load(File.read(File.expand_path("../.github/workflows/#{name}", __dir__)))
  end

  def test_update_workflow_auto_merges_patch_releases_only
    steps = workflow("influxdb-update.yaml").fetch("jobs").fetch("update").fetch("steps")
    script = steps.map { |s| s.fetch("run", "") }.join("\n")
    assert_match(/if \[\[ "\$\{BUMP\}" == "patch" \]\]; then\s+gh pr merge --auto/, script)
  end

  def test_update_workflow_always_builds_from_main
    steps = workflow("influxdb-update.yaml").fetch("jobs").fetch("update").fetch("steps")
    checkout = steps.find { |s| s.fetch("uses", "").start_with?("actions/checkout@") }
    assert_equal "main", checkout.fetch("with").fetch("ref")
  end

  def test_update_workflow_only_closes_older_app_version_prs
    script = workflow("influxdb-update.yaml").fetch("jobs").fetch("update").fetch("steps")
                                             .map { |s| s.fetch("run", "") }.join("\n")
    assert_match(/\.author\.login == \\"app\/\$\{APP_SLUG\}\\"/, script)
    assert_match(/isCrossRepository/, script)
    assert_match(/baseRefName == \\"main\\"/, script)
    assert_match(/sort -V/, script)
  end

  def test_tag_release_does_not_drop_queued_runs
    refute workflow("tag-release.yaml").key?("concurrency")
  end

  def test_workflows_use_pinned_app_token_and_read_only_default
    %w[influxdb-update.yaml tag-release.yaml].each do |name|
      wf = workflow(name)
      assert_equal({ "contents" => "read" }, wf.fetch("permissions"), name)
      uses = wf.fetch("jobs").values.flat_map { |j| j.fetch("steps") }.map { |s| s.fetch("uses", nil) }.compact
      app = uses.find { |u| u.start_with?("actions/create-github-app-token@") }
      assert_match(/@[0-9a-f]{40}\z/, app, name)
    end
  end
end
