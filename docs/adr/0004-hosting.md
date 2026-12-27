# ADR 0004: The web app runs on the free plan of Railway

Status: Superseded by [ADR 0005](0005-own-server.md)
Date: 2026-12-27

## Context

The team needs to reach the web app of ADR 0003, and hosting should cost nothing for now. The app sets the terms: one
instance, a disk that stays for the count of searches, HTTPS, requests of up to 25 seconds, and a Docker image built from
the root of the repository.

It uses about 130 MB of memory at rest, and 358 MB at most while we downloaded the airport list and opened 200 pages. With
256 MB it was stopped for lack of memory. Memory during real price searches was not measured. The disk holds 2.3 MB.

Prices and terms were read on the websites of the hosts on 2026-12-27, without tax. Nothing was tried on any of them.

| Host | A month | Fits | Why, or why not |
|---|---|---|---|
| **Railway Free** | $0, no card | yes | 512 MB, a 0.5 GB disk and $5 of use; stops when that is used up |
| Fly.io Free | $0 up to $5 of use, card needed | barely | 512 MB in Singapore is about $4.83; above $5 the whole month is billed |
| Render Free | $0 | no | no disk that stays |
| Google Cloud free tier | $0 | not chosen | a server of our own to look after, in the United States only |
| Railway Hobby | $5, more above $5 of use | yes | always on, and the region can be chosen |
| Render Starter | $7.25 | yes | always on, at a fixed price |
| DigitalOcean Droplet | $7.20 with weekly backups | yes | a server of our own to look after |
| Hetzner (CPX12) | €15.99 | yes | a server of our own to look after |

Heroku and DigitalOcean App Platform have no disk that stays, so they do not fit.

## Decision

- The app runs on the Free plan of Railway as one service, with a volume at `/app/web/storage`. No card is entered, so there
  can be no bill.
- Railway builds `web/Dockerfile` from `master`, after CI passes.
- `RADAR_PASSWORD`, `SECRET_KEY_BASE` and a new SerpApi key are entered in Railway by the owner, never in the repository.
- The team uses the address that Railway gives, which comes with HTTPS.
- When sleeping or the limits get in the way, move to Railway Hobby or Render Starter.

## Consequences

- The app sleeps after 5 to 10 minutes without traffic. The next visitor waits for it to start, which took 6 seconds on our
  computer, and may see a 502 error first. Opening the page again is then enough.
- The region cannot be chosen, so pages may be slower from Thailand.
- When the $5 of a month is used up, the app stops until the next month. At 130 MB, memory costs about $1.30 for a whole
  month without sleep, so this is unlikely.
- A new account starts with a trial of 30 days. After it, somebody has to switch to the Free plan and deploy again. An
  account that Railway has not verified through GitHub has limited access to the internet, which could block searches.
- Railway gives the disk to root. The container therefore starts as root, hands the disk to user 1000, and only then starts
  the app as that user.
- Railway does not build an image with a `VOLUME` line, so the image has none. A disk has to be attached by hand. Without
  one the app runs, but the count starts again with every release.
- Anyone who can merge to `master` can deploy. Protect `master` first.
- Moving to another host stays easy: the image does not depend on Railway, and the disk holds only the count and a list that
  can be downloaded again.
- Opening the site to the public still needs the decision named in ADR 0003.

## Sources

Railway: [free plan](https://docs.railway.com/pricing/free-plan),
[prices and limits](https://docs.railway.com/reference/pricing/plans), [volumes](https://docs.railway.com/volumes),
[no `VOLUME` line](https://station.railway.com/questions/build-from-dockerfile-error-the-volume-8a90b885) ·
Fly.io: [free plan](https://fly.io/docs/about/free-plan/), [prices](https://fly.io/docs/about/pricing/) ·
Render: [free plan](https://render.com/docs/free), [prices](https://render.com/pricing) ·
[Google Cloud free tier](https://docs.cloud.google.com/free/docs/free-cloud-features) ·
DigitalOcean: [Droplets](https://www.digitalocean.com/pricing/droplets),
[backups](https://docs.digitalocean.com/products/backups/details/pricing/),
[App Platform limits](https://docs.digitalocean.com/products/app-platform/details/limits/) ·
[Hetzner in Singapore](https://www.hetzner.com/cloud-singapore/) ·
[Heroku dynos](https://devcenter.heroku.com/articles/dynos)
