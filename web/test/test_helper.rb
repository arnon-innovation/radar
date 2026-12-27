ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

# Tests never reach a real platform or download a list, even when keys are set.
TravelRadar.configure { |config| TravelRadar.providers.each_key { |name| config.provider name, enabled: false } }

class FakePlatform < TravelRadar::Provider
  BASE_URL = "".freeze
  class << self
    attr_accessor :answer, :queries
  end

  def flights(query)
    self.class.queries << query
    self.class.answer.call(query)
  end
  alias_method :hotels, :flights
end
TravelRadar.register_provider(:fake, FakePlatform)

class FakeDirectory < TravelRadar::Directory
  AIRPORTS = [
    [ "BKK", "Suvarnabhumi Airport", "Bangkok", "TH", "ท่าอากาศยานสุวรรณภูมิ", %w[กรุงเทพมหานคร กรุงเทพฯ] ],
    [ "DMK", "Don Mueang International Airport", "Bangkok", "TH", "ท่าอากาศยานดอนเมือง", %w[กรุงเทพมหานคร] ],
    [ "NRT", "Narita International Airport", "Narita", "JP", "ท่าอากาศยานนานาชาตินาริตะ", %w[โตเกียว] ],
    [ "XSS", "<script>alert(1)</script>", nil, "US", nil, [] ]
  ].map do |code, name, city, country, local_name, local_keywords|
    TravelRadar::Airport.new(iata_code: code, icao_code: nil, name: name, city: city, country: country, latitude: 0.0,
                             longitude: 0.0, size: "large_airport", scheduled_service: true, keywords: [],
                             local_name: local_name, local_keywords: local_keywords)
  end

  attr_accessor :down

  def place(text)
    raise TravelRadar::ProviderError, "down" if down
    return unless text == "ภูเก็ต"

    TravelRadar::Place.new(name: text, kind: "province", country: "TH", latitude: 7.9, longitude: 98.3, radius: 57_000)
  end

  private

  def all_airports = down ? raise(TravelRadar::ProviderError, "down") : AIRPORTS
end

module TravelRadar
  FAKE_DIRECTORY = FakeDirectory.new
  singleton_class.remove_method(:directory)
  def self.directory = FAKE_DIRECTORY
end

module ActiveSupport
  class TestCase
    parallelize(workers: :number_of_processors)

    setup do
      Rails.cache.clear
      TravelRadar.directory.down = false
      TravelRadar.configure { |config| config.provider :fake, api_key: "test-key", enabled: true }
      FakePlatform.queries = []
      FakePlatform.answer = ->(_query) { [ offer ] }
    end

    def with_config(**values)
      old = values.to_h { |name, _| [ name, Rails.configuration.x.public_send(name) ] }
      values.each { |name, value| Rails.configuration.x.public_send(:"#{name}=", value) }
      yield
    ensure
      old.each { |name, value| Rails.configuration.x.public_send(:"#{name}=", value) }
    end

    def segment(from: "BKK", to: "NRT", number: "VZ832", departs: "2027-02-10T10:05", arrives: "2027-02-10T18:00", **more)
      TravelRadar::Segment.new(origin: from, destination: to, flight_number: number, airline_name: "Thai Vietjet Air",
                               departs_at: departs, arrives_at: arrives, **more)
    end

    def leg(*segments, minutes: 355)
      TravelRadar::Leg.new(origin: segments.first.origin, destination: segments.last.destination, segments: segments,
                           departs_at: segments.first.departs_at, arrives_at: segments.last.arrives_at,
                           duration_minutes: minutes, stops: segments.size - 1)
    end

    def offer(price: 7933, legs: [ leg(segment) ], provider: :fake, booking_url: "https://example.com/book", **more)
      TravelRadar::FlightOffer.new(provider: provider, price: TravelRadar::Money.of(price, "THB"), legs: legs,
                                   booking_url: booking_url, **more)
    end

    def room(price: 9000, name: "Thee Bangkok", provider: :fake, seller: "Google Hotels", nights: 2, **more)
      TravelRadar::HotelOffer.new(provider: provider, name: name, seller: seller, nights: nights,
                                  price: TravelRadar::Money.of(price, "THB"), property_type: "hotel", **more)
    end
  end
end
