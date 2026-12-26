# frozen_string_literal: true

require "test_helper"

class SearchTest < RadarTest
  def test_merges_platforms_cheapest_first_and_groups_the_same_flight
    results = search({ duffel: platform(body: duffel_answer(duffel_offer, duffel_offer(amount: "8000", numbers: ["999"]))),
                       serpapi: platform(body: { best_flights: [google_flight] }),
                       travelpayouts: platform(body: { success: true, currency: "thb", data: [aviasales_ticket] }) })
              .flights(flight_query(currency: "THB"))

    assert_equal %i[travelpayouts duffel serpapi duffel], results.map(&:provider)
    assert_equal "7000.00 THB", results.cheapest.price.to_s
    assert results.complete?
    group = results.groups.first
    assert_equal [%i[travelpayouts serpapi duffel], :travelpayouts], [group.providers, group.best.provider]
    assert_equal 2, results.groups.size
  end

  def test_groups_the_same_hotel_whatever_the_case_of_its_name
    results = search({ liteapi: platform(body: liteapi_answer(liteapi_room)),
                       serpapi: platform(body: { properties: [google_property] }) }).hotels(hotel_query(currency: "THB"))

    assert_equal([%w[Agoda Booking.com LiteAPI]], results.groups.map { |group| group.offers.map(&:seller) })
  end

  def test_hotels_with_thai_names_are_not_mixed_up
    names = %w[โรงแรมสยาม โรงแรมสีลม]
    results = search({ serpapi: platform(body: { properties: names.map { |n| google_property(name: n) } }) }).hotels(hotel_query)

    assert_equal names, results.groups.map { |group| group.best.name }.sort
  end

  def test_another_currency_is_ranked_last_unless_it_can_be_converted
    fakes = { duffel: platform(body: duffel_answer(duffel_offer(amount: "250", currency: "USD"))),
              serpapi: platform(body: { best_flights: [google_flight(price: 9500)] }) }

    results = search(fakes).flights(flight_query(currency: "THB"))
    assert_equal %i[serpapi duffel], results.map(&:provider), "250 USD is not less than 9500 THB"
    assert_equal :serpapi, results.cheapest.provider

    exchange = ->(amount, from, to) { amount * 35 if [from, to] == %w[USD THB] }
    results = search(fakes, exchange: exchange).flights(flight_query(currency: "THB"))
    assert_equal ["250.00 USD", "8750.00 THB"], [results.cheapest.price.to_s, results.cheapest.comparable_price.to_s]
  end

  def test_one_failing_platform_does_not_lose_the_others
    results = search({ duffel: platform(status: 503, body: "<html>down</html>"),
                       serpapi: platform(body: { best_flights: [google_flight] }) }).flights(flight_query)

    assert_equal [{ duffel: :failed, serpapi: :ok }, 1], [results.statuses, results.size]
    assert_equal [false, false, "HTTP 503"], [results.complete?, results.failed?, results.errors[:duffel].message]
  end

  def test_nothing_found_is_not_the_same_as_everything_failed
    down = search({ duffel: platform(status: 500) }).flights(flight_query)
    none = search({ duffel: platform(body: duffel_answer) }).flights(flight_query)

    assert_equal [[true, true], [true, false]], ([down, none].map { |r| [r.empty?, r.failed?] })
  end

  def test_error_kinds
    { 401 => TravelRadar::AuthenticationError, 403 => TravelRadar::AuthenticationError,
      429 => TravelRadar::RateLimitError, 400 => TravelRadar::ProviderError }.each do |status, error|
      fake = platform(status: status, body: { errors: [{ title: "Bad", message: "Nope" }] })
      found = search({ duffel: fake }).flights(flight_query).errors[:duffel]
      assert_equal [error, "HTTP #{status}: Nope"], [found.class, found.message]
    end
  end

  def test_unexpected_formats_and_dead_servers_are_reported
    odd = search({ duffel: platform(body: { data: {} }) }).flights(flight_query).errors[:duffel]
    text = search({ duffel: platform(body: "hello") }).flights(flight_query).errors[:duffel]
    dead = platform.tap(&:close)
    @platforms.delete(dead)
    refused = search({ duffel: dead }).flights(flight_query).errors[:duffel]

    assert_equal ["answer not understood (KeyError)", "answer is not JSON", "connection failed (Errno::ECONNREFUSED)"],
                 [odd, text, refused].map(&:message)
  end

  def test_a_slow_platform_does_not_hold_up_the_search
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    results = search({ duffel: platform(delay: 3), serpapi: platform(body: { best_flights: [google_flight] }) },
                     timeout: 0.5).flights(flight_query)

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1.5
    assert_equal [TravelRadar::TimeoutError, 1], [results.errors[:duffel].class, results.size]
  end

  def test_keys_never_show_up
    fake = platform(status: 401, body: { error: "Invalid API key secret-key" })
    configuration = TravelRadar::Configuration.new(env: {})
    configuration.provider(:serpapi, api_key: "secret-key", base_url: fake.url)
    results = TravelRadar::Search.new(configuration).flights(flight_query)

    assert_equal "HTTP 401: Invalid API key [key]", results.errors[:serpapi].message
    [configuration.inspect, configuration.active_providers.inspect, results.to_json].each { |s| refute_includes s, "secret-key" }
  end

  def test_max_stops_holds_even_if_a_platform_ignores_it
    fake = platform(body: { success: true, data: [aviasales_ticket(transfers: 2), aviasales_ticket(transfers: 1)] })

    assert_equal [1], search({ travelpayouts: fake }).flights(flight_query(max_stops: 1)).map(&:stops)
  end

  def test_json
    results = search({ duffel: platform(body: duffel_answer(duffel_offer)) }).flights(flight_query(currency: "THB"))
    json = JSON.parse(results.to_json)

    assert_equal [{ "amount" => "9000.00", "currency" => "THB" }, "TG641", { "duffel" => "ok" }],
                 [json["offers"][0]["price"], json["offers"][0]["legs"][0]["segments"][0]["flight_number"], json["statuses"]]
    assert_equal json["offers"][0], JSON.parse(results.first.to_json)
  end
end
