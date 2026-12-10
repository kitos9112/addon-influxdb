#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "net/http"
require "optparse"
require "time"

REQUIRED_ARCHES = %w[amd64 arm64].freeze
EDITIONS = %w[core enterprise].freeze
HUB_TAGS = "https://hub.docker.com/v2/repositories/library/influxdb/tags"

options = {
  dockerfile: "influxdb/Dockerfile",
  config: "influxdb/config.yaml",
  changelog: "influxdb/CHANGELOG.md",
  min_age_hours: 24,
  now: Time.now.utc,
  write: false,
}
OptionParser.new do |o|
  o.on("--dockerfile PATH") { |v| options[:dockerfile] = v }
  o.on("--config PATH") { |v| options[:config] = v }
  o.on("--changelog PATH") { |v| options[:changelog] = v }
  o.on("--tags PATH", "Read Docker Hub tags from a JSON file instead of the network") { |v| options[:tags] = v }
  o.on("--min-age-hours N", Integer) { |v| options[:min_age_hours] = v }
  o.on("--now TIME") { |v| options[:now] = Time.parse(v) }
  o.on("--github-output PATH") { |v| options[:github_output] = v }
  o.on("--write") { options[:write] = true }
end.parse!

def fetch_tags
  EDITIONS.flat_map do |edition|
    url = "#{HUB_TAGS}?page_size=100&name=-#{edition}"
    results = []
    while url
      response = Net::HTTP.get_response(URI(url))
      abort "Docker Hub returned #{response.code} for #{url}" unless response.is_a?(Net::HTTPSuccess)
      page = JSON.parse(response.body)
      results.concat(page.fetch("results"))
      url = page["next"]
    end
    results
  end
end

def version_key(version)
  version.split(".").map(&:to_i)
end

dockerfile = File.read(options[:dockerfile])
pinned = EDITIONS.map do |edition|
  match = dockerfile.match(/^FROM influxdb:(\d+\.\d+\.\d+)-#{edition} AS #{edition}$/)
  abort "Dockerfile has no pinned influxdb #{edition} image" unless match
  match[1]
end
abort "Dockerfile pins core #{pinned[0]} but enterprise #{pinned[1]}" unless pinned.uniq.size == 1
current = pinned.first

tags = options[:tags] ? JSON.parse(File.read(options[:tags])) : fetch_tags
cutoff = options[:now] - (options[:min_age_hours] * 3600)

ready = Hash.new { |h, k| h[k] = [] }
tags.each do |tag|
  match = tag.fetch("name").match(/\A(\d+\.\d+\.\d+)-(core|enterprise)\z/)
  next unless match
  arches = tag.fetch("images", []).select { |i| i["os"] == "linux" }.map { |i| i["architecture"] }
  next unless (REQUIRED_ARCHES - arches).empty?
  next if Time.parse(tag.fetch("last_updated")) > cutoff

  ready[match[1]] << match[2]
end
releases = ready.select { |_, editions| (EDITIONS - editions).empty? }.keys

current_major = version_key(current).first
newer = releases.select { |v| (version_key(v) <=> version_key(current)) == 1 }
same_major = newer.select { |v| version_key(v).first == current_major }
next_major = newer.reject { |v| version_key(v).first == current_major }.max_by { |v| version_key(v) }
target = same_major.max_by { |v| version_key(v) }

outputs = { "updated" => target ? "true" : "false", "current" => current }
outputs["major_available"] = next_major if next_major

if target
  config = File.read(options[:config])
  addon = config[/^version: (\d+\.\d+\.\d+)$/, 1] or abort "config has no MAJOR.MINOR.PATCH version"
  major, minor, patch = version_key(addon)
  bump = version_key(target)[1] == version_key(current)[1] ? "patch" : "minor"
  addon_version = bump == "patch" ? "#{major}.#{minor}.#{patch + 1}" : "#{major}.#{minor + 1}.0"
  outputs.merge!("target" => target, "bump" => bump, "addon_version" => addon_version)

  if options[:write]
    File.write(options[:dockerfile], dockerfile.gsub(/^FROM influxdb:#{Regexp.escape(current)}-/, "FROM influxdb:#{target}-"))
    File.write(options[:config], config.sub(/^version: .*$/, "version: #{addon_version}"))

    entry = +"## #{addon_version}\n\n- Bump InfluxDB 3 Core and Enterprise to #{target}\n" \
             "  ([release notes](https://docs.influxdata.com/influxdb3/core/release-notes/)).\n"
    if bump == "minor"
      entry << "- **Back up before updating.** InfluxDB minor releases can change the on-disk\n" \
               "  catalog so the previous add-on version cannot read it. Check the release\n" \
               "  notes and keep a Home Assistant backup taken before this update.\n"
    end
    changelog = File.exist?(options[:changelog]) ? File.read(options[:changelog]) : "# Changelog\n"
    changelog = changelog.sub(/\A# Changelog\n+/) { "# Changelog\n\n#{entry}\n" }
    File.write(options[:changelog], changelog)
  end
end

warn "InfluxDB #{next_major} is available but needs a manual major upgrade" if next_major
lines = outputs.map { |k, v| "#{k}=#{v}" }
puts lines
File.open(options[:github_output], "a") { |f| f.puts(lines) } if options[:github_output]
