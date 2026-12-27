# Radar

[![CI](https://github.com/arnon-innovation/radar/actions/workflows/ci.yml/badge.svg?branch=master)](https://github.com/arnon-innovation/radar/actions/workflows/ci.yml)

Search flights and hotels across several travel platforms at once and compare the prices: Google Flights and Google Hotels
(through SerpApi), Duffel, Aviasales (Travelpayouts) and LiteAPI.

| Folder | What it is |
|---|---|
| [travel_radar](travel_radar) | The Ruby gem that asks the platforms and puts their answers in one format. It also has free lists of airports, airlines and hotels. Anyone can use it in their own project. |
| [web](web) | The search pages for the team, in Thai, built on the gem: flights with their return, hotels, and the booking sites of one hotel. |
| [docs/adr](docs/adr) | The decisions behind both, and why they were made. |

## Use the gem

```ruby
gem "travel_radar", github: "arnon-innovation/radar", glob: "travel_radar/*.gemspec"
```

```ruby
flights = TravelRadar.flights(from: "BKK", to: "NRT", depart_on: "2027-02-01", currency: "THB")
flights.cheapest.price.to_s
```

You need a key of your own for at least one platform. The [README of the gem](travel_radar/README.md) lists the platforms and
explains the rest.

## Run the web app

```bash
ruby travel_radar/script/set_keys.rb
cd web && bin/setup
```

The first command saves your keys on your computer, outside git. The [README of the web app](web/README.md) has the settings,
the tests and how to deploy.

## Change something

`master` only takes pull requests that pass CI. Never commit a key: this repository is public.

## License

The gem is under the [MIT License](travel_radar/LICENSE.txt).
