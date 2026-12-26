# ADR 0003: A new Rails application shows the search

Status: Proposed
Date: 2026-12-27

## Context

The Rails application of 2017 runs on Rails 5.2 alpha and Ruby 2.4, has one page and no longer works. ADR 0001 left moving
it to the gem as separate work. The team wants a page to search flights, and hotels later.

## Decision

- A new application in `web/` replaces the old one instead of upgrading it: Rails 8.1, Hotwire, no JavaScript build step.
  Removing the old application is a separate change.
- It uses the gem from `travel_radar/` by path, so both change together.
- It is for the team only. Everyone shares one password (`RADAR_PASSWORD`), and production refuses requests without one.
- Results are kept on disk for 30 minutes. SQLite counts the searches sent, and the application stops at
  `RADAR_MONTHLY_SEARCHES` (240 of the 250 a month in the free SerpApi plan).
- The page loads at once and a frame in it runs the search within the web request, without a job queue.
- The gem also finds airports by their names in another language. The names come from Wikidata, as the airlines do in
  ADR 0002.

## Consequences

- One search holds a server thread for up to 25 seconds. That is fine for a team, not for the public.
- The count follows the calendar month and this server only. The SerpApi plan may renew on another day, and searches made
  elsewhere with the same key are not counted.
- Opening the site to the public needs another decision: quota, sources of prices, and legal advice about SerpApi.
- The server needs a disk that survives a restart, for the count.
