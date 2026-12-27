# Radar web

Flight and hotel search for the team, on top of the [travel_radar](../travel_radar) gem. See [ADR 0003](../docs/adr/0003-search-web-app.md).

## What it does

The pages are in Thai, and so can be the names of airports and cities typed in them.

- **Flights:** one way or round trip, for up to 9 adults and children. For a round trip from Google Flights, choose an
  outbound flight to see its return flights with the price of the whole trip.
- **Hotels:** one room for up to 6 adults and 6 children. The same hotel on two platforms is one entry. A button compares
  the booking sites of one hotel.
- Offers can be sorted, and filtered to direct flights or to hotels without rentals.

It does not book: the links lead to the sites that sell. A search, the return flights of one flight and the booking sites of
one hotel each count as one search of the monthly limit. The same search within 30 minutes
(5 when a platform failed) comes from the cache and is free.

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
| `SERPAPI_API_KEY`, `LITEAPI_API_KEY`, `DUFFEL_ACCESS_TOKEN`, `TRAVELPAYOUTS_TOKEN` | Keys of the platforms. At least one is needed. Hotels need one of the first two. |
| `RADAR_PASSWORD` | Shared password, with any user name. Required in production. |
| `RADAR_MONTHLY_SEARCHES` | Searches a month, flights, return flights, hotels and price comparisons together, before the app stops. 240 when not set. |
| `SECRET_KEY_BASE` | Required in production. |

With `LITEAPI_API_KEY` set, the place of a hotel search is looked up on OpenStreetMap ([ADR 0006](../docs/adr/0006-place-lookup.md)).
LiteAPI sells through partners only, so its prices have no booking link.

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
- **Requests of 40 seconds.** A search can take 25, and looking up a new place comes before it.

It runs on our own server ([ADR 0005](../docs/adr/0005-own-server.md)). Put the secrets in a file there that only the owner
can read (`chmod 600 radar.env`), never in the image:

```
RADAR_PASSWORD=...
SECRET_KEY_BASE=...
SERPAPI_API_KEY=...
```

Add the keys of other platforms in the same way. `openssl rand -hex 64` makes a `SECRET_KEY_BASE`. Then start the app, for the web server in front of it only:

```bash
docker run -d --name radar-web --restart unless-stopped --env-file radar.env -p 127.0.0.1:3000:3000 -v radar_storage:/app/web/storage radar-web
```

Download the airport list once. Otherwise the first visitor waits up to a minute for it:

```bash
docker exec radar-web bin/docker-entrypoint bin/rails directory:download
```

Start every command through `bin/docker-entrypoint`: a shell in the container is root, and the app cannot write to files
that root makes. For a new version, build the image again, remove the container with `docker rm -f radar-web` and start it
as above: the volume keeps the count. `/up` is the health check and needs no password.
