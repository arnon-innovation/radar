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

The tests use a fake platform and never spend quota. GitHub runs them for every pull request, together with the tests of the
gem and a check of the Docker image.

## Deploy

The image is built from the root of the repository, because the app uses the gem next to it:

```bash
docker build -f web/Dockerfile -t radar-web . && web/test/docker_smoke.sh radar-web
```

The second command starts the image without any key and checks it. What the host has to offer:

- **A disk that stays**, mounted at `/app/web/storage`. The container starts as root, gives the disk to user 1000 and runs
  the app as that user. The disk holds the count of searches and the airport list. Hosts that start every release with an
  empty disk do not fit: the count would begin at zero again.
- **HTTPS in front of the app.** The app speaks HTTP on `PORT` (3000 when not set) and trusts the host for the rest. The
  password travels with every request, so never open the port itself to the internet.
- **One instance.** The count lives in SQLite, so a second instance would count on its own.
- **Requests of 30 seconds.** A search can take 25.

Set `RADAR_PASSWORD`, `SECRET_KEY_BASE` (`openssl rand -hex 64`) and a platform key as secrets of the host, never in the
image. Use `/up` as the health check: it needs no password.

After the first start, run `bin/docker-entrypoint bin/rails directory:download` in the container. Otherwise the first
visitor waits up to a minute for the airport list. Start every command this way: a shell in the container is root, and the
app cannot write to files that root makes.

### Railway

[ADR 0004](../docs/adr/0004-hosting.md) chose its free plan. The settings of the service:

- Source: this repository, branch `master`, with **Wait for CI** on. Leave the root directory empty.
- Variables: `RAILWAY_DOCKERFILE_PATH=web/Dockerfile`, and the secrets above. Railway sets `PORT` itself.
- A volume at `/app/web/storage`. Do not set `RAILWAY_RUN_UID`.
- Health check path: `/up`.
