# ADR 0006: OpenStreetMap finds the place of a hotel search

Status: Proposed
Date: 2026-12-27

## Context

LiteAPI needs a country with the city, or coordinates. The hotel page of the web app has one field for the place, and
people type Thai names in it. Google Hotels understands those, LiteAPI does not promise to. LiteAPI has a place search of
its own, which costs USD 0.01 a request.

## Decision

- `TravelRadar.directory.place` gives the coordinates of a city or district by its name in any language. It asks
  Nominatim, the public search server of OpenStreetMap, which ADR 0002 already uses for hotels.
- An answer is kept on disk for 30 days, so a place is looked up once.
- The web app looks a place up only when LiteAPI has a key, and only when a search is sent, not while someone types.
- When the place is not found or the server is down, LiteAPI is skipped, the page says so, and Google Hotels still answers.

## Consequences

- The name of the place goes to a public server outside the team. Nothing else about the search does.
- The page must credit OpenStreetMap.
- The public server allows one request a second and no suggestions while typing. A site for the public needs its own.
- LiteAPI searches at most 20 km around the center, so a large province is not covered whole.
