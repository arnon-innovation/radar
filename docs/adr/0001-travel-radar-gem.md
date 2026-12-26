# ADR 0001: Search moves into the travel_radar gem

Status: Approved
Date: 2026-12-27

## Context

The Rails application of 2017 asks one Amadeus sandbox endpoint for a fixed route. That sandbox no longer exists, and
Amadeus closed its self-service APIs in July 2026. We want search across several platforms that other projects can
reuse.

## Decision

- Search lives in a plain Ruby gem, `travel_radar/`, that does not depend on Rails.
- Each platform is a provider behind the same two methods, `flights(query)` and `hotels(query)`.
- The first providers are Duffel, Travelpayouts, LiteAPI and SerpApi, because they give keys without a partner contract.
- Platforms are asked in parallel. One failing is reported in the results and does not fail the search.
- Prices in different currencies are never ranked against each other without a conversion.

## Consequences

- Skyscanner, Booking.com, Agoda and Expedia need a partner agreement. Each can be added later as a provider.
- Each user of the gem brings their own keys and accepts the terms of each platform.
- The Rails application is unchanged and still broken. Moving it to the gem is separate work.
