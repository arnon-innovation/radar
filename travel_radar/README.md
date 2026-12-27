# travel_radar

Search flights and hotels across several travel platforms with one call. The platforms are asked in parallel, their
answers are put in one format, and the offers come back cheapest first.

| Platform | Provider | Flights | Hotels | Prices | Key |
|---|---|---|---|---|---|
| [Duffel](https://duffel.com) | `:duffel` | yes | no | live, bookable | `DUFFEL_ACCESS_TOKEN` |
| [Travelpayouts / Aviasales](https://www.travelpayouts.com) | `:travelpayouts` | yes (economy) | no | seen in the last 48 hours | `TRAVELPAYOUTS_TOKEN` |
| [LiteAPI](https://www.liteapi.travel) | `:liteapi` | no | yes | live, bookable | `LITEAPI_API_KEY` |
| [SerpApi](https://serpapi.com) (Google Flights, Google Hotels) | `:serpapi` | yes | yes, booking sites for one hotel at a time | as shown by Google | `SERPAPI_API_KEY` |

Every platform needs a key of your own. A platform without a key is left out.

## Install

Ruby 3.2 or later. The gem is not on RubyGems yet:

```ruby
gem "travel_radar", github: "arnon-innovation/radar", glob: "travel_radar/*.gemspec"
```

## Use

```ruby
require "travel_radar"

# Keys come from the environment variables above, or from here.
TravelRadar.configure do |config|
  config.provider :duffel, api_key: "..."
  config.provider :travelpayouts, enabled: false # leave a platform out, even when it has a key
  config.timeout = 25 # seconds, for the whole search
end

flights = TravelRadar.flights(from: "BKK", to: "NRT", depart_on: "2027-02-01", return_on: "2027-02-08",
                              adults: 2, children_ages: [5], cabin: :economy, max_stops: 1, currency: "THB")
flights.cheapest.price.to_s # "18500.00 THB", for all passengers
flights.fastest
flights.each { |offer| puts [offer.provider, offer.price, offer.stops, offer.booking_url].join(" ") }

hotels = TravelRadar.hotels(city: "Bangkok", country: "TH", check_in: "2027-02-01", check_out: "2027-02-03",
                            adults: 2, currency: "THB")
hotels.groups.each do |group| # the same hotel on several platforms
  puts "#{group.best.name}: #{group.offers.map { |o| "#{o.seller} #{o.price}" }.join(", ")}"
end

# The booking sites of one hotel, from Google Hotels only. This is another search, so it uses quota again.
offer = hotels.find { |found| found.provider == :serpapi }
TravelRadar.hotels(city: "Bangkok", country: "TH", check_in: "2027-02-01", check_out: "2027-02-03", currency: "THB",
                   hotel_ids: { offer.provider => offer.hotel_id })
           .each { |site| puts "#{site.seller} #{site.price} #{site.booking_url}" }

flights.to_json # for an API or a frontend
```

Google Flights gives only the outbound flights of a round trip, with the price of the whole trip (`missing_return` is true).
Search the same trip again with the offer someone chose to get its return flights. This uses quota again:

```ruby
trip = { from: "BKK", to: "NRT", depart_on: "2027-02-01", return_on: "2027-02-08", currency: "THB" }
outbound = TravelRadar.flights(**trip).find(&:missing_return)
TravelRadar.flights(**trip, outbound: outbound).each { |offer| puts "#{offer.legs.last.departs_at} #{offer.price}" }
```

Hotels can also be searched with `latitude:`, `longitude:` and `radius:` (meters), and for several rooms with
`rooms: [{ adults: 2 }, { adults: 1, children_ages: [6] }]`.

Google shows prices as seen from the United States unless you set a country:
`config.provider :serpapi, gl: "th"`.

## Lists without prices, free

Airports, airlines, places and hotels from open data. No key and no quota:

```ruby
directory = TravelRadar.directory

directory.airports("bangkok").map(&:iata_code)  # ["BKK", "DMK"]
directory.airports("TYO")                       # the airports of Tokyo first, then weaker matches
directory.airline("TG").name                    # "Thai Airways"
directory.airlines(country: "TH")
directory.place("ภูเก็ต")                        # coordinates and size of a city or district, in any language, or nil
directory.hotels(city: "Bangkok", country: "TH", radius: 5000) # nearest to the city center first
directory.hotels(latitude: 7.89, longitude: 98.30, kinds: %w[hotel hostel])
```

| List | Source | License | Kept on disk |
|---|---|---|---|
| Airports | [OurAirports](https://ourairports.com/data/) | public domain | 30 days |
| Airlines, airport names | [Wikidata](https://www.wikidata.org) | CC0 | 30 days |
| Hotels | [OpenStreetMap](https://www.openstreetmap.org/copyright) | ODbL: show "© OpenStreetMap contributors" | 7 days |
| Places | OpenStreetMap | ODbL, as above | 30 days |

- Set `config.language = "th"` to also find airports by their Thai names: `directory.airports("กรุงเทพ")`. Any language of
  Wikidata works. The first call then takes up to a minute, and airports without a name there keep the English one.
  `names_error` tells when some names could not be had.
- The first call downloads the list, which takes a few seconds. `config.cache_dir` says where it is kept.
- When a source is down an older copy is used. Without one, `TravelRadar::ProviderError` is raised.
- Volunteers write this data. Hotels can be missing or lack an address, stars or a phone number, and some airlines
  that stopped flying are still listed.
- Hotels come from the public Overpass server, which is meant for light use. For a busy site run your own and use
  `TravelRadar::Directory.new(urls: { hotels: "https://overpass.example.com/api/interpreter" })`.
- `place` asks the public Nominatim server, which allows [one request a second](https://operations.osmfoundation.org/policies/nominatim/)
  and no suggestions while someone types. For more, run your own and set `urls: { places: "..." }`. Give the coordinates to
  `TravelRadar.hotels` to search LiteAPI for a city whose country you do not know.
- There is no free, current list of routes or timetables. To see who flies where on a date, use `TravelRadar.flights`.

## Before you show a price

- `offer.mode` is `:live`, `:cached` or `:test`. Never show `:test` offers to customers: they come from a sandbox.
- `offer.estimated` is true when the total was worked out from a price per person or per night.
- `offer.missing_return` is true for round trips from Google Flights: the price is for the whole trip, but the return
  flight is not chosen yet. Search again with `outbound:` to choose it.
- Duffel quotes in the currency of your account. An offer in another currency has no `comparable_price` and is listed
  last, unless you set `config.exchange = ->(amount, from, to) { ... }`.
- Google Hotels mixes in vacation rentals: check `offer.property_type`. In a search by city it names the
  booking site for those only. For hotels the seller is "Google Hotels" and there is no `booking_url`, only the hotel's
  own `website`. Ask for one hotel with `hotel_ids` to get its booking sites. Only Google Hotels can do that so far.
- `pay_at_property` lists hotel fees that are not in the price.
- `offer.sponsored` is true for a booking site that Google Hotels shows as an advertisement only.
- `suggested_price` is the public selling price given by LiteAPI. LiteAPI asks you to show that one in public listings.

## When a platform fails

The search still returns what the others found.

```ruby
flights.statuses  # { duffel: :ok, travelpayouts: :skipped, serpapi: :failed }
flights.errors    # { serpapi: #<TravelRadar::RateLimitError: HTTP 429: ...> }
flights.skipped   # { travelpayouts: "only has economy fares" }
flights.complete? # false: a cheaper offer may be missing
flights.failed?   # true when no platform answered, so "empty" does not mean "sold out"
```

A search that makes no sense raises `TravelRadar::InvalidQuery`. A search that no configured platform can do raises
`TravelRadar::ConfigurationError`.

## Add a platform

```ruby
class MyPlatform < TravelRadar::Provider
  BASE_URL = "https://api.example.com"
  env_key "MY_PLATFORM_KEY"

  def hotels(query) # and/or flights(query)
    answer = http.get(url("/hotels"), params: { city: query.city }, headers: { "X-Key" => api_key })
    answer["items"].map do |item|
      TravelRadar::HotelOffer.new(provider: name, name: item["name"], seller: "My Platform", nights: query.nights,
                                  price: TravelRadar::Money.of(item["total"], query.currency))
    end
  end
end

TravelRadar.register_provider :my_platform, MyPlatform
```

## Limits

- It searches. Booking and payment are not included.
- Hotels are matched by name only, so the same hotel under two names shows up twice.
- Google Hotels gives the first page only, about 20 places.
- Results are not cached. Each search uses the quota of every configured platform.

## Develop

```bash
bundle install && bundle exec rake test
```

## License

[MIT](LICENSE.txt). It covers the code. The data keeps the terms of each platform and of the open data sources above.
