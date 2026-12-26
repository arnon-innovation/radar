# frozen_string_literal: true

require "minitest/autorun"
require "socket"
require "travel_radar"

# A small real HTTP server, so that the tests cover the whole path down to Net::HTTP.
class FakePlatform
  Request = Struct.new(:verb, :path, :params, :headers, :body)

  attr_reader :requests, :url

  def initialize(status: 200, body: {}, delay: 0)
    @requests = []
    @server = TCPServer.new("127.0.0.1", 0)
    @url = "http://127.0.0.1:#{@server.addr[1]}"
    @thread = Thread.new { loop { serve(@server.accept, status, body, delay) } }
    @thread.report_on_exception = false
  end

  def close
    @thread.kill
    @server.close
  end

  private

  def serve(socket, status, body, delay)
    verb, target = socket.gets.split
    headers = {}
    while (line = socket.gets.chomp) != ""
      key, value = line.split(": ", 2)
      headers[key.downcase] = value
    end
    sent = socket.read(headers["content-length"].to_i)
    uri = URI(target)
    @requests << Request.new(verb, uri.path, URI.decode_www_form(uri.query.to_s).to_h, headers,
                             sent.empty? ? nil : JSON.parse(sent))
    body = body.call(@requests.last) if body.is_a?(Proc)
    sleep delay
    text = body.is_a?(String) ? body : JSON.generate(body)
    text = "" if status == 204
    socket.write "HTTP/1.1 #{status} X\r\nContent-Length: #{text.bytesize}\r\nConnection: close\r\n\r\n#{text}"
  rescue Errno::EPIPE, Errno::ECONNRESET
    nil
  ensure
    socket.close
  end
end

class RadarTest < Minitest::Test
  DEPART = Date.today + 30
  BACK = Date.today + 37

  def teardown = @platforms&.each(&:close)

  def platform(**answer)
    FakePlatform.new(**answer).tap { |platform| (@platforms ||= []) << platform }
  end

  # A search that only knows the given platforms: { duffel: FakePlatform }.
  def search(platforms, timeout: 5, exchange: nil, **options)
    configuration = TravelRadar::Configuration.new(env: {})
    configuration.timeout = timeout
    configuration.exchange = exchange
    platforms.each { |name, fake| configuration.provider(name, api_key: "secret-key", base_url: fake.url, **options) }
    TravelRadar::Search.new(configuration)
  end

  def flight_query(**changes)
    TravelRadar::FlightQuery.new(from: "BKK", to: "NRT", depart_on: DEPART, **changes)
  end

  def hotel_query(**changes)
    TravelRadar::HotelQuery.new(city: "Bangkok", country: "TH", check_in: DEPART, check_out: DEPART + 2, **changes)
  end

  # Answers shaped like the examples in the documentation of each platform.

  def duffel_answer(*offers) = { data: { id: "orq_1", offers: offers } }

  def duffel_offer(amount: "9000.00", currency: "THB", live: true, numbers: ["641"])
    stops = ["BKK", *Array.new(numbers.size - 1, "HKG"), "NRT"]
    segments = numbers.each_with_index.map do |number, i|
      { origin: { iata_code: stops[i] }, destination: { iata_code: stops[i + 1] }, duration: "PT05H40M",
        departing_at: "#{DEPART}T08:00:00", arriving_at: "#{DEPART}T15:40:00", marketing_carrier_flight_number: number,
        marketing_carrier: { iata_code: "TG", name: "Thai Airways" }, operating_carrier: { name: "Thai Smile" } }
    end
    { id: "off_1", total_amount: amount, total_currency: currency, live_mode: live,
      expires_at: "2027-01-01T00:00:00Z", slices: [{ duration: "PT#{5 * numbers.size}H40M", segments: segments }] }
  end

  def google_flight(price: 8500, number: "TG 641")
    { flights: [{ departure_airport: { id: "BKK", time: "#{DEPART} 08:00" }, airline: "THAI", flight_number: number,
                  plane_and_crew_by: "Thai Smile",
                  arrival_airport: { id: "NRT", time: "#{DEPART} 15:40" }, duration: 340 }],
      total_duration: 340, price: price, booking_token: "tok" }.compact
  end

  def aviasales_ticket(**changes)
    { origin: "BKK", destination: "TYO", origin_airport: "BKK", destination_airport: "NRT", price: 7000,
      airline: "TG", flight_number: "641", departure_at: "#{DEPART}T08:00:00+07:00", transfers: 0,
      duration: 340, duration_to: 340, duration_back: 0, link: "/search/BKK0102TYO1?t=x" }.merge(changes)
  end

  def liteapi_room(amount: 5000, type: "standard", fees: nil, tag: "RFN")
    { offerId: "offer-#{amount}", rateType: type, offerRetailRate: { amount: amount, currency: "THB" },
      suggestedSellingPrice: { amount: amount + 500, currency: "THB", source: "booking.com" },
      rates: [{ name: "Deluxe King", boardName: "Room Only", retailRate: { taxesAndFees: fees },
                cancellationPolicies: { refundableTag: tag } }] }
  end

  def liteapi_answer(*rooms, **extra)
    { data: [{ hotelId: "lp1", roomTypes: rooms }],
      hotels: [{ id: "lp1", name: "Siam Hotel", rating: 8.5, main_photo: "http://img", address: "1 Rama I" }] }
      .merge(extra)
  end

  def google_property(**changes)
    { type: "hotel", name: "SIAM Hotel", property_token: "p1", link: "https://siam.example", gps_coordinates: { latitude: 13.7, longitude: 100.5 },
      rate_per_night: { extracted_lowest: 2300 }, total_rate: { extracted_lowest: 4599 }, overall_rating: 4.4, reviews: 120,
      prices: [{ source: "Booking.com", rate_per_night: { extracted_lowest: 2400 }, free_cancellation: true },
               { source: "Agoda", rate_per_night: { extracted_lowest: 2300 } }] }.merge(changes)
  end
end
