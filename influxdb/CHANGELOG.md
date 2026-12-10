# Changelog

## 1.2.0

- Update InfluxDB 3 Explorer from 1.9.0 to 1.12.0, which replaces the Node.js
  backend with a single native binary.
- Explorer upgrades its existing database in `/data/explorer` on first start.
  Back up before updating: the upgrade moves Explorer's saved data into new
  tables, so after a rollback to 1.1.0 Explorer starts without it.
- Explorer now picks up the InfluxDB connection, admin token and default
  database from the add-on at every start. The generated
  `/data/explorer/config/config.json` is no longer read; fresh installs no
  longer start Explorer without the admin token.

## 1.1.0

- Bump InfluxDB 3 Core and Enterprise to 3.12.3
  ([release notes](https://docs.influxdata.com/influxdb3/core/release-notes/)).
- **Back up before updating.** InfluxDB 3.12 changes the catalog so that
  add-on 1.0.x (InfluxDB 3.11) cannot read it. Rolling back requires a Home
  Assistant backup taken before this update. See the "Upgrading to InfluxDB
  3.12" section of the documentation.
