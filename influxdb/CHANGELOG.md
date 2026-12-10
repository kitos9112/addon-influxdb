# Changelog

## 1.1.0

- Bump InfluxDB 3 Core and Enterprise to 3.12.3
  ([release notes](https://docs.influxdata.com/influxdb3/core/release-notes/)).
- **Back up before updating.** InfluxDB 3.12 changes the catalog so that
  add-on 1.0.x (InfluxDB 3.11) cannot read it. Rolling back requires a Home
  Assistant backup taken before this update. See the "Upgrading to InfluxDB
  3.12" section of the documentation.
