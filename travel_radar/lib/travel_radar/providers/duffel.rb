# frozen_string_literal: true

module TravelRadar
  module Providers
    # Flights sold by airlines through Duffel. https://duffel.com/docs/api/offer-requests
    # A quote comes in the billing currency of the Duffel account, whatever currency was searched.
    class Duffel < Provider
      BASE_URL = "https://api.duffel.com"
      env_key "DUFFEL_ACCESS_TOKEN"

      def flights(query)
        # Duffel must give up on slow airlines before the search does, or every offer is lost.
        supplier_timeout = ((@timeout - 3) * 1000).clamp(2000, 60_000).to_i
        answer = http.post(url("/air/offer_requests"),
                           params: { return_offers: true, supplier_timeout: supplier_timeout },
                           headers: { "Authorization" => "Bearer #{api_key}", "Duffel-Version" => "v2" },
                           body: { data: body(query) })
        answer.fetch("data").fetch("offers").map { |offer| flight_offer(offer) }
      end

      private

      def body(query)
        slices = [slice(query.from, query.to, query.depart_on)]
        slices << slice(query.to, query.from, query.return_on) if query.round_trip?
        passengers = Array.new(query.adults) { { type: "adult" } } + query.children_ages.map { |age| { age: age } }
        { slices: slices, passengers: passengers, cabin_class: query.cabin,
          max_connections: query.max_stops }.compact
      end

      def slice(origin, destination, date)
        { origin: origin, destination: destination, departure_date: date.iso8601 }
      end

      def flight_offer(offer)
        FlightOffer.new(provider: name, id: offer["id"], mode: offer["live_mode"] ? :live : :test,
                        price: Money.of(offer.fetch("total_amount"), offer.fetch("total_currency")),
                        legs: offer.fetch("slices").map { |slice| leg(slice) }, expires_at: offer["expires_at"])
      end

      def leg(slice)
        segments = slice.fetch("segments").map { |segment| segment(segment) }
        Leg.new(origin: segments.first.origin, destination: segments.last.destination,
                departs_at: segments.first.departs_at, arrives_at: segments.last.arrives_at,
                duration_minutes: minutes(slice["duration"]), stops: segments.size - 1, segments: segments)
      end

      def segment(segment)
        carrier = segment.fetch("marketing_carrier")
        number = segment["marketing_carrier_flight_number"]
        Segment.new(airline_code: carrier["iata_code"], airline_name: carrier["name"],
                    flight_number: number && "#{carrier["iata_code"]}#{number}",
                    operating_airline: segment.dig("operating_carrier", "name"),
                    origin: segment.dig("origin", "iata_code"), destination: segment.dig("destination", "iata_code"),
                    departs_at: local_time(segment["departing_at"]), arrives_at: local_time(segment["arriving_at"]),
                    duration_minutes: minutes(segment["duration"]))
      end

      # ISO 8601: "PT02H26M", "P1DT2H5M".
      def minutes(duration)
        match = duration&.match(/\AP(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:[\d.]+S)?)?\z/) or return
        days, hours, mins = match.captures.map(&:to_i)
        (((days * 24) + hours) * 60) + mins
      end
    end
  end
end
