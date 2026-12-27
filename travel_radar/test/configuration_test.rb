# frozen_string_literal: true

require "test_helper"

class ConfigurationTest < RadarTest
  def names(env: {}, &block)
    TravelRadar::Configuration.new(env: env).tap { |c| block&.call(c) }.active_providers.map(&:name)
  end

  def test_keys_come_from_the_environment_or_the_configuration
    assert_empty names
    assert_empty names(env: { "DUFFEL_ACCESS_TOKEN" => "" })
    assert_equal %i[duffel serpapi], names(env: { "DUFFEL_ACCESS_TOKEN" => "a", "SERPAPI_API_KEY" => "b" })
    assert_equal %i[liteapi], names { |c| c.provider(:liteapi, api_key: "a") }
    assert_empty names(env: { "SERPAPI_API_KEY" => "b" }) { |c| c.provider(:serpapi, enabled: false) }
    assert_raises(TravelRadar::ConfigurationError) { names { |c| c.provider(:nope, api_key: "a") } }
  end

  def test_searching_without_a_suitable_platform
    error = assert_raises(TravelRadar::ConfigurationError) { search({ duffel: platform }).hotels(hotel_query) }
    assert_match(/hotels/, error.message)
  end

  def test_a_platform_of_your_own
    klass = Class.new(TravelRadar::Provider) do
      const_set(:BASE_URL, "https://example.test")
      def hotels(query)
        [TravelRadar::HotelOffer.new(provider: name, name: "Mine", seller: "Me", nights: query.nights,
                                     price: TravelRadar::Money.of(10, "USD"))]
      end
    end
    TravelRadar.register_provider(:mine, klass)

    assert_equal ["Mine"], search({ mine: platform }).hotels(hotel_query).map(&:name)
  ensure
    TravelRadar.providers.delete(:mine)
  end

  def test_bad_flight_searches
    [{ from: "Bangkok" }, { to: "BKK" }, { depart_on: "01/02/2027" }, { depart_on: "2017-09-06" },
     { return_on: DEPART - 1 }, { adults: 0 }, { adults: "2" }, { adults: 5, children_ages: [3] * 5 },
     { children_ages: [18] }, { cabin: :sofa }, { max_stops: 3 }, { currency: "baht" }].each do |change|
      assert_raises(TravelRadar::InvalidQuery, change.inspect) { flight_query(**change) }
    end
    assert_equal "BKK", flight_query(from: " bkk ").from
  end

  def test_return_flights_are_only_asked_for_an_offer_that_misses_them
    offer = TravelRadar::FlightOffer.new(provider: :serpapi, id: "dep", price: nil, legs: [], missing_return: true)
    assert_same offer, flight_query(return_on: BACK, outbound: offer).outbound
    [{ outbound: offer }, { return_on: BACK, outbound: "dep" }, { return_on: BACK, outbound: offer.with(id: nil) },
     { return_on: BACK, outbound: offer.with(missing_return: false) }].each do |change|
      assert_raises(TravelRadar::InvalidQuery, change.inspect) { flight_query(**change) }
    end
  end

  def test_bad_hotel_searches
    [{ city: " " }, { check_out: DEPART }, { country: "Thailand" }, { rooms: [] }, { adults: 0 }, { radius: 0 },
     { nationality: "THA" }, { hotel_ids: { serpapi: "" } }, { hotel_ids: { serpapi: nil } }].each do |change|
      assert_raises(TravelRadar::InvalidQuery, change.inspect) { hotel_query(**change) }
    end
  end
end
