# ADR 0005: The web app runs on our own server

Status: Approved
Date: 2026-12-27

## Context

ADR 0004 chose the free plan of Railway. We already have a server, so the limits of a free plan are not needed.

## Decision

- The web app runs on our own server, from the image of `web/Dockerfile`. This replaces ADR 0004.
- It is deployed once the repository is finished, by hand. Nothing deploys on a merge.

## Consequences

- The server has to offer what the [README of the web app](../../web/README.md#deploy) lists: a disk that stays, HTTPS in
  front of the app, one instance, and requests of 30 seconds.
- Updates, backups and the certificate of the server are ours to look after.
- The image stays usable on other hosts.
