# frozen_string_literal: true

require "test_helper"

class ProvidersTest < RadarTest
  def test_duffel_sends_the_trip_and_reads_the_offer
    fake = platform(body: duffel_answer(duffel_offer(numbers: %w[600 520])))
    offer = search({ duffel: fake }).flights(
      flight_query(return_on: BACK, adults: 2, children_ages: [1, 8], cabin: :business, max_stops: 1, currency: "THB")
    ).first

    request = fake.requests.first
    assert_equal ["POST", "/air/offer_requests"], [request.verb, request.path]
    assert_equal ["Bearer secret-key", "v2"], request.headers.values_at("authorization", "duffel-version")
    assert_equal({ "return_offers" => "true", "supplier_timeout" => "2000" }, request.params)
    assert_equal({ "slices" => [{ "origin" => "BKK", "destination" => "NRT", "departure_date" => DEPART.iso8601 },
                                { "origin" => "NRT", "destination" => "BKK", "departure_date" => BACK.iso8601 }],
                   "passengers" => [{ "type" => "adult" }, { "type" => "adult" }, { "age" => 1 }, { "age" => 8 }],
                   "cabin_class" => "business", "max_connections" => 1 }, request.body["data"])

    assert_equal ["9000.00 THB", :live, "off_1", 1, 640],
                 [offer.price.to_s, offer.mode, offer.id, offer.stops, offer.duration_minutes]
    leg = offer.legs.first
    assert_equal ["BKK", "NRT", "#{DEPART}T08:00"], [leg.origin, leg.destination, leg.departs_at]
    assert_equal [%w[TG600 TG520], "Thai Smile"], [leg.segments.map(&:flight_number), leg.segments.first.operating_airline]
  end

  def test_duffel_reads_multi_day_durations_and_marks_test_data
    raw = duffel_offer(live: false)
    raw[:slices][0][:duration] = "P1DT2H5M"
    offer = search({ duffel: platform(body: duffel_answer(raw)) }).flights(flight_query).first

    assert_equal [1565, :test], [offer.duration_minutes, offer.mode]
  end

  def test_travelpayouts_gives_cached_fares_multiplied_by_seats
    fake = platform(body: { success: true, currency: "thb", data: [aviasales_ticket] })
    offer = search({ travelpayouts: fake }).flights(flight_query(adults: 2, children_ages: [0, 5], currency: "THB")).first

    request = fake.requests.first
    assert_equal ["/aviasales/v3/prices_for_dates", "secret-key"], [request.path, request.headers["x-access-token"]]
    assert_equal ["BKK", "NRT", DEPART.iso8601, "true", "thb", nil],
                 request.params.values_at("origin", "destination", "departure_at", "one_way", "currency", "return_at")
    refute_includes request.params.values, "secret-key"
    assert_equal ["21000.00 THB", :cached, true], [offer.price.to_s, offer.mode, offer.estimated]
    assert_equal "https://www.aviasales.com/search/BKK0102TYO1?t=x", offer.booking_url
  end

  def test_travelpayouts_round_trip_has_both_legs
    ticket = aviasales_ticket(return_at: "#{BACK}T10:00:00+09:00", return_transfers: 1, duration_back: 500)
    fake = platform(body: { success: true, currency: "usd", data: [ticket] })
    offer = search({ travelpayouts: fake }).flights(flight_query(return_on: BACK)).first

    assert_equal ["false", BACK.iso8601], fake.requests.first.params.values_at("one_way", "return_at")
    assert_equal [%w[BKK NRT], %w[NRT BKK]], offer.legs.map { |leg| [leg.origin, leg.destination] }
    assert_equal [1, 840, nil, false], [offer.stops, offer.duration_minutes, offer.match_key, offer.estimated]
  end

  def test_travelpayouts_does_not_answer_a_business_search_with_economy_fares
    fake = platform
    results = search({ travelpayouts: fake }).flights(flight_query(cabin: :business))

    assert_equal [{ travelpayouts: :skipped }, []], [results.statuses, fake.requests]
    assert_equal "only has economy fares", results.skipped[:travelpayouts]
  end

  def test_travelpayouts_failure_with_status_200
    results = search({ travelpayouts: platform(body: { success: false, data: {}, error: "bad date" }) }).flights(flight_query)

    assert_equal "bad date", results.errors[:travelpayouts].message
  end

  def test_google_flights
    fake = platform(body: { best_flights: [google_flight], other_flights: [google_flight(price: nil)],
                            search_metadata: { google_flights_url: "https://www.google.com/travel/flights?x" } })
    results = search({ serpapi: fake }).flights(flight_query(children_ages: [1, 8, 14], max_stops: 0, currency: "THB"))
    offer = results.first

    assert_equal({ "engine" => "google_flights", "type" => "2", "departure_id" => "BKK", "arrival_id" => "NRT",
                   "outbound_date" => DEPART.iso8601, "travel_class" => "1", "stops" => "1", "adults" => "2",
                   "children" => "1", "infants_on_lap" => "1", "currency" => "THB", "hl" => "en",
                   "api_key" => "secret-key" }, fake.requests.first.params)
    assert_equal 1, results.size, "a flight without a price is left out"
    assert_equal ["8500.00 THB", 0, 340, "TG641"],
                 [offer.price.to_s, offer.stops, offer.duration_minutes, offer.legs.first.segments.first.flight_number]
    assert_equal "https://www.google.com/travel/flights?x", offer.booking_url
    assert_equal "Thai Smile", offer.legs.first.segments.first.operating_airline
  end

  def test_google_flights_round_trip_says_the_return_is_missing
    fake = platform(body: { other_flights: [google_flight] })
    offer = search({ serpapi: fake }).flights(flight_query(return_on: BACK)).first

    assert_equal ["1", BACK.iso8601], fake.requests.first.params.values_at("type", "return_date")
    assert_equal [true, nil, nil], [offer.missing_return, offer.duration_minutes, offer.match_key]
  end

  def test_google_flights_gives_the_return_flights_of_one_outbound_flight
    outbound = google_flight.merge(departure_token: "dep", booking_token: nil).compact
    back = google_flight(price: 9100, number: "TG 643")
    back[:flights][0].merge!(departure_airport: { id: "NRT", time: "#{BACK} 17:00" }, arrival_airport: { id: "BKK", time: "#{BACK} 22:00" })
    fake = platform(body: ->(request) { { best_flights: [request.params["departure_token"] ? back : outbound] } })
    other = platform
    search = search({ serpapi: fake, duffel: other })
    chosen = search({ serpapi: fake }).flights(flight_query(return_on: BACK, currency: "THB")).first
    results = search.flights(flight_query(return_on: BACK, currency: "THB", outbound: chosen))
    offer = results.first

    assert_equal ["dep", "1", "BKK", "NRT", BACK.iso8601],
                 fake.requests.last.params.values_at("departure_token", "type", "departure_id", "arrival_id", "return_date")
    assert_equal [%w[BKK NRT], %w[NRT BKK]], offer.legs.map { |leg| [leg.origin, leg.destination] }
    assert_equal ["9100.00 THB", "tok", false, 680, "TG641@#{DEPART}|TG643@#{BACK}"],
                 [offer.price.to_s, offer.id, offer.missing_return, offer.duration_minutes, offer.match_key]
    assert_equal [{ duffel: "did not offer this outbound flight" }, 0], [results.skipped, other.requests.size]
  end

  def test_google_without_results_is_empty_but_other_errors_are_failures
    none = platform(body: { error: "Google Flights hasn't returned any results for this query." })
    assert_equal [{ serpapi: :ok }, 0], search({ serpapi: none }).flights(flight_query).then { |r| [r.statuses, r.size] }

    broke = platform(body: { error: "Your account has run out of searches." })
    assert_match(/run out/, search({ serpapi: broke }).flights(flight_query).errors[:serpapi].message)
  end

  def test_google_hotels_gives_one_offer_per_booking_site
    fake = platform(body: { properties: [google_property, google_property(name: "Other", prices: nil).compact] })
    results = search({ serpapi: fake }).hotels(hotel_query(children_ages: [0, 6], currency: "THB"))

    assert_equal ["google_hotels", "Bangkok, TH", DEPART.iso8601, (DEPART + 2).iso8601, "2", "2", "1,6"],
                 fake.requests.first.params.values_at("engine", "q", "check_in_date", "check_out_date", "adults",
                                                      "children", "children_ages")
    assert_equal [["Agoda", "4599.00 THB", false], ["Google Hotels", "4599.00 THB", false],
                  ["Booking.com", "4800.00 THB", true]],
                 (results.map { |offer| [offer.seller, offer.price.to_s, offer.estimated] })
    assert_equal ["2299.50 THB", 5, "hotel", "https://siam.example"],
                 [results.first.price_per_night.to_s, results.first.rating_scale, results.first.property_type,
                  results.first.website]
  end

  def test_google_hotels_names_the_booking_sites_of_one_hotel
    site = ->(name, nightly, total) { { source: name, link: "https://google.example/#{name}", rate_per_night: { extracted_lowest: nightly }, total_rate: { extracted_lowest: total } } }
    fake = platform(body: google_property(prices: [site["Trip.com", 2300, 4599], site["Agoda", 2400, 4801]],
                                          featured_prices: [site["Agoda", 2500, 5000], site["Booking.com", 2350, 4700]]))
    other = platform
    results = search({ serpapi: fake, liteapi: other }).hotels(hotel_query(currency: "THB", hotel_ids: { "serpapi" => "p1" }))

    assert_equal ["p1", "Bangkok, TH"], fake.requests.first.params.values_at("property_token", "q")
    assert_equal [["Trip.com", "4599.00 THB"], ["Booking.com", "4700.00 THB"], ["Agoda", "4801.00 THB"]],
                 (results.map { |offer| [offer.seller, offer.price.to_s] })
    assert_equal [false, "https://google.example/Trip.com", "p1"],
                 [results.any?(&:estimated), results.first.booking_url, results.first.hotel_id]
    assert_equal ["Booking.com"], results.select(&:sponsored).map(&:seller), "Agoda is in the list as well"
    assert_equal [{ liteapi: "has no id for this hotel" }, 0], [results.skipped, other.requests.size]
  end

  def test_google_hotels_with_no_price_for_one_hotel
    bare = google_property(prices: nil, rate_per_night: nil, total_rate: nil).compact
    results = search({ serpapi: platform(body: bare) }).hotels(hotel_query(hotel_ids: { serpapi: "p1" }))

    assert_equal [{ serpapi: :ok }, 0], [results.statuses, results.size]
  end

  def test_liteapi_is_not_asked_for_one_hotel
    fake = platform
    results = search({ liteapi: fake }).hotels(hotel_query(hotel_ids: { liteapi: "lp1" }))

    assert_equal ["cannot be asked for one hotel yet", 0], [results.skipped[:liteapi], fake.requests.size]
  end

  def test_google_hotels_skips_what_it_cannot_search
    results = search({ serpapi: platform }).hotels(hotel_query(rooms: [{ adults: 2 }, { adults: 1 }]))
    assert_equal "searches one room at a time", results.skipped[:serpapi]

    results = search({ serpapi: platform }).hotels(hotel_query(city: nil, latitude: 13.7, longitude: 100.5))
    assert_equal "searches by city, not by coordinates", results.skipped[:serpapi]
  end

  def test_liteapi_takes_the_cheapest_rate_that_may_be_shown_to_the_public
    fees = [{ included: true, amount: 100, currency: "THB" }, { included: false, amount: 197.53, currency: "THB" }]
    fake = platform(body: liteapi_answer(liteapi_room(amount: 3000, type: "package"), liteapi_room(amount: 6000),
                                         liteapi_room(amount: 5000, fees: fees, tag: "NRFN")))
    results = search({ liteapi: fake })
              .hotels(hotel_query(rooms: [{ adults: 2, children_ages: [6] }, { adults: 1 }], nationality: "TH", currency: "THB"))
    offer = results.first

    request = fake.requests.first
    assert_equal ["/hotels/rates", "secret-key"], [request.path, request.headers["x-api-key"]]
    assert_equal ["Bangkok", "TH", "TH", [{ "adults" => 2, "children" => [6] }, { "adults" => 1, "children" => [] }]],
                 request.body.values_at("cityName", "countryCode", "guestNationality", "occupancies")
    assert_equal [1, "Siam Hotel", "5000.00 THB", "5500.00 THB", ["197.53 THB"], false, :live],
                 [results.size, offer.name, offer.price.to_s, offer.suggested_price.to_s,
                  offer.pay_at_property.map(&:to_s), offer.refundable, offer.mode]
  end

  def test_liteapi_by_coordinates_sandbox_and_no_availability
    fake = platform(body: liteapi_answer(liteapi_room, sandbox: true))
    offer = search({ liteapi: fake }).hotels(hotel_query(city: nil, country: nil, latitude: 13.7, longitude: 100.5)).first
    assert_equal [13.7, 100.5, 5000, nil], fake.requests.first.body.values_at("latitude", "longitude", "radius", "cityName")
    assert_equal :test, offer.mode

    empty = search({ liteapi: platform(status: 204) }).hotels(hotel_query)
    assert_equal [{ liteapi: :ok }, true], [empty.statuses, empty.empty?]

    assert_match(/country/, search({ liteapi: platform }).hotels(hotel_query(country: nil)).skipped[:liteapi])
  end
end
