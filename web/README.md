# Radar web

Flight and hotel search for the team, on top of the [travel_radar](../travel_radar) gem. See [ADR 0003](../docs/adr/0003-search-web-app.md).

## Run it on your computer

Needs Ruby 3.4.13. Save a key first with `ruby ../travel_radar/script/set_keys.rb`.

```bash
bin/setup
```

This installs the gems, creates the database, downloads the airport list (up to a minute) and starts the app on
http://localhost:3000. After that, `bin/dev` is enough.

## Settings

| Variable | Meaning |
|---|---|
| `SERPAPI_API_KEY`, `DUFFEL_ACCESS_TOKEN`, `TRAVELPAYOUTS_TOKEN` | Keys of the platforms. At least one is needed. Hotels need `SERPAPI_API_KEY`: LiteAPI also asks for a country, which the page does not have. |
| `RADAR_PASSWORD` | Shared password, with any user name. Required in production. |
| `RADAR_MONTHLY_SEARCHES` | Searches a month, flights, hotels and price comparisons together, before the app stops. 240 when not set. |
| `SECRET_KEY_BASE` | Required in production. |

Without `RADAR_PASSWORD` the app is open to anyone who can reach it in development, so do not share your development server.

## Test

```bash
bin/rails test && bin/brakeman && bin/bundler-audit
```

The tests use a fake platform and never spend quota.
