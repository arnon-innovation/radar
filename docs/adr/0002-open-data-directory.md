# ADR 0002: Lists of airports, airlines and hotels come from open data

Status: Proposed
Date: 2026-12-27

## Context

Every price search uses paid or limited quota. Lists of airports, airlines and hotels do not need prices, and open data
has them.

## Decision

- `TravelRadar.directory` gives these lists. It is separate from the providers, because its entries have no price.
- Airports come from OurAirports (public domain) and airlines from Wikidata (CC0). OpenFlights was rejected: its airline
  list was last changed in 2017.
- Hotels come from OpenStreetMap through the public Overpass server (ODbL).
- The data is downloaded on first use and kept on disk, not shipped in the gem: it stays current, and the gem carries no
  ODbL data.
- The `csv` gem becomes a dependency. Ruby 3.4 no longer includes it by default.

## Consequences

- Whoever shows the hotels must credit OpenStreetMap. A database made from them falls under the ODbL.
- The public Overpass server is for light use. A busy site needs its own.
- There is no free source of current routes, timetables, prices or availability.
