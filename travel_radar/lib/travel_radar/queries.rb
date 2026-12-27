# frozen_string_literal: true

require "date"

module TravelRadar
  module QueryChecks
    private

    def invalid!(message) = raise(InvalidQuery, message)

    def date(value, name)
      return value.to_date if value.respond_to?(:to_date) && !value.is_a?(String)

      Date.strptime(value.to_s, "%Y-%m-%d")
    rescue Date::Error
      invalid!("#{name} must be a date (YYYY-MM-DD), got #{value.inspect}")
    end

    # One day of slack: "today" may already be tomorrow on the server.
    def upcoming(value, name)
      date(value, name).tap { |d| invalid!("#{name} is in the past: #{d}") if d < Date.today - 1 }
    end

    def code(value, pattern, name)
      value.to_s.strip.upcase.tap { |c| invalid!("#{name} is not valid: #{value.inspect}") unless c.match?(pattern) }
    end

    def count(value, range, name)
      return value if value.is_a?(Integer) && range.cover?(value)

      invalid!("#{name} must be a whole number in #{range}, got #{value.inspect}")
    end
  end

  class FlightQuery
    include QueryChecks

    CABINS = %i[economy premium_economy business first].freeze

    attr_reader :from, :to, :depart_on, :return_on, :adults, :children_ages, :cabin, :max_stops, :currency, :outbound

    # outbound asks for the return flights that go with an offer whose missing_return is true. Search for the same trip
    # as the one that gave the offer. Only the platform of the offer is asked.
    def initialize(from:, to:, depart_on:, return_on: nil, adults: 1, children_ages: [], cabin: :economy,
                   max_stops: nil, currency: "USD", outbound: nil)
      @from = code(from, /\A[A-Z]{3}\z/, "from (IATA code)")
      @to = code(to, /\A[A-Z]{3}\z/, "to (IATA code)")
      invalid!("from and to are the same") if @from == @to
      @depart_on = upcoming(depart_on, "depart_on")
      @return_on = return_on && date(return_on, "return_on")
      invalid!("return_on is before depart_on") if @return_on && @return_on < @depart_on
      @adults = count(adults, 1..9, "adults")
      @children_ages = children_ages.map { |age| count(age, 0..17, "children_ages") }
      invalid!("at most 9 passengers per search") if @adults + @children_ages.size > 9
      @cabin = cabin.to_sym
      invalid!("cabin must be one of #{CABINS.join(", ")}") unless CABINS.include?(@cabin)
      @max_stops = max_stops && count(max_stops, 0..2, "max_stops")
      @currency = code(currency, /\A[A-Z]{3}\z/, "currency")
      @outbound = outbound
      invalid!("outbound must be an offer of a round trip without its return flight") unless outbound.nil? || open_return?
    end

    def round_trip? = !return_on.nil?
    def infants = children_ages.count { |age| age < 2 }
    def seats = adults + children_ages.size - infants

    private

    def open_return? = round_trip? && outbound.is_a?(FlightOffer) && outbound.missing_return && !outbound.id.nil?
  end

  class HotelQuery
    include QueryChecks

    attr_reader :city, :country, :latitude, :longitude, :radius, :check_in, :check_out, :rooms,
                :nationality, :currency, :hotel_ids

    # One room by default. For several, pass rooms: [{ adults: 2 }, { adults: 1, children_ages: [6] }].
    # hotel_ids asks for the prices of one hotel only: { serpapi: offer.hotel_id }. Each platform has its own ids, so
    # the platforms that are not named are skipped.
    def initialize(check_in:, check_out:, city: nil, country: nil, latitude: nil, longitude: nil, radius: 5000,
                   adults: 2, children_ages: [], rooms: nil, nationality: nil, currency: "USD",
                   hotel_ids: {})
      @city = city.to_s.strip.then { |c| c unless c.empty? }
      @latitude = latitude
      @longitude = longitude
      invalid!("give a city, or latitude and longitude") unless @city || coordinates?
      @radius = count(radius, 1..100_000, "radius (meters)")
      @country = country && code(country, /\A[A-Z]{2}\z/, "country (2 letters)")
      @check_in = upcoming(check_in, "check_in")
      @check_out = date(check_out, "check_out")
      invalid!("check_out must be after check_in") unless @check_out > @check_in
      @rooms = (rooms || [{ adults: adults, children_ages: children_ages }]).map { |room| room(**room) }
      invalid!("rooms is empty") if @rooms.empty?
      @nationality = nationality && code(nationality, /\A[A-Z]{2}\z/, "nationality (2 letters)")
      @currency = code(currency, /\A[A-Z]{3}\z/, "currency")
      @hotel_ids = hotel_ids.to_h.transform_keys(&:to_sym)
      invalid!("hotel_ids must be ids by platform") unless @hotel_ids.values.all? { |id| id.is_a?(String) && !id.empty? }
    end

    def nights = (check_out - check_in).to_i
    def coordinates? = !latitude.nil? && !longitude.nil?

    private

    def room(adults: 2, children_ages: [])
      { adults: count(adults, 1..9, "adults"),
        children_ages: children_ages.map { |age| count(age, 0..17, "children_ages") } }
    end
  end
end
