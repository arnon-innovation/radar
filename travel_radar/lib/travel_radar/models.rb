# frozen_string_literal: true

require "bigdecimal"

module TravelRadar
  Money = Data.define(:amount, :currency) do
    # Goes through to_s so that a JSON float such as 197.53 stays 197.53.
    def self.of(amount, currency)
      new(amount: BigDecimal(amount.to_s), currency: currency.to_s.upcase)
    end

    def *(other) = with(amount: amount * other)
    def /(other) = with(amount: (amount / other).round(2))
    def to_s = "#{format("%.2f", amount)} #{currency}"
    def to_h = { amount: format("%.2f", amount), currency: currency }
  end

  # Turns nested offers into plain hashes, ready for JSON.
  module Serializable
    def self.dump(value)
      case value
      when Array then value.map { |v| dump(v) }
      when Data then value.to_h.transform_values { |v| dump(v) }
      else value
      end
    end

    def as_json(*) = Serializable.dump(self)
    def to_json(*args) = as_json.to_json(*args)
  end

  # Times are "YYYY-MM-DDTHH:MM" strings in the local time of the airport.
  Segment = Data.define(:airline_code, :airline_name, :flight_number, :operating_airline,
                        :origin, :destination, :departs_at, :arrives_at, :duration_minutes) do
    include Serializable

    def initialize(airline_code: nil, airline_name: nil, flight_number: nil, operating_airline: nil,
                   arrives_at: nil, duration_minutes: nil, **rest)
      super
    end
  end

  Leg = Data.define(:origin, :destination, :departs_at, :arrives_at, :duration_minutes, :stops, :segments) do
    include Serializable

    def initialize(arrives_at: nil, duration_minutes: nil, **rest) = super
  end

  # mode is :live, :cached (a price seen earlier) or :test (sandbox data, never show it to customers).
  # price is what the platform quoted; comparable_price is that price in the searched currency, or nil.
  FlightOffer = Data.define(:provider, :id, :price, :comparable_price, :legs, :mode, :estimated,
                            :missing_return, :booking_url, :expires_at) do
    include Serializable

    def initialize(id: nil, comparable_price: nil, mode: :live, estimated: false, missing_return: false,
                   booking_url: nil, expires_at: nil, **rest)
      super
    end

    def stops = legs.map(&:stops).max

    # Only meaningful when every leg of the trip is known.
    def duration_minutes
      minutes = legs.map(&:duration_minutes)
      minutes.sum unless missing_return || minutes.any?(&:nil?)
    end

    # Equal for the same flights sold by different platforms; nil when the flights are not fully known.
    def match_key
      return if missing_return

      segments = legs.flat_map(&:segments)
      return if segments.size != legs.sum { |leg| leg.stops + 1 } || segments.any? { |s| s.flight_number.nil? }

      segments.map { |s| "#{s.flight_number}@#{s.departs_at[0, 10]}" }.join("|")
    end
  end

  # price covers the whole stay and every room. pay_at_property lists the fees on top of it, one for each currency.
  # website is the hotel's own site, which may ask another price; booking_url leads to this offer.
  # sponsored is true when the platform shows the offer as an advertisement.
  HotelOffer = Data.define(:provider, :id, :hotel_id, :name, :seller, :price, :comparable_price, :nights,
                           :pay_at_property, :suggested_price, :mode, :estimated, :address, :latitude,
                           :longitude, :stars, :rating, :rating_scale, :review_count, :room_name, :board,
                           :refundable, :image_url, :booking_url, :property_type, :website, :sponsored) do
    include Serializable

    def initialize(id: nil, hotel_id: nil, comparable_price: nil, pay_at_property: nil, suggested_price: nil,
                   mode: :live, estimated: false, address: nil, latitude: nil, longitude: nil, stars: nil,
                   rating: nil, rating_scale: nil, review_count: nil, room_name: nil, board: nil,
                   refundable: nil, image_url: nil, booking_url: nil, property_type: nil, website: nil,
                   sponsored: false, **rest)
      super
    end

    def price_per_night = price / nights

    def match_key
      key = name.downcase.gsub(/[^\p{L}\p{M}\p{N}]+/, " ").strip
      key unless key.empty?
    end
  end
end
