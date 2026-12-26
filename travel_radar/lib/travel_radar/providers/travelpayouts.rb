# frozen_string_literal: true

module TravelRadar
  module Providers
    # Fares that Aviasales users found in the last 48 hours: cheap and fast, but not a live quote.
    # https://support.travelpayouts.com/hc/en-us/articles/203956163
    class Travelpayouts < Provider
      BASE_URL = "https://api.travelpayouts.com"
      SITE = "https://www.aviasales.com"
      env_key "TRAVELPAYOUTS_TOKEN"

      def flights(query)
        skip!("only has economy fares") unless query.cabin == :economy

        answer = http.get(url("/aviasales/v3/prices_for_dates"), params: params(query),
                                                                 headers: { "X-Access-Token" => api_key })
        raise ProviderError, answer["error"] || "search refused" unless answer["success"]

        currency = answer["currency"] || query.currency
        answer.fetch("data").map { |ticket| flight_offer(ticket, currency, query) }
      end

      private

      def params(query)
        { origin: query.from, destination: query.to, departure_at: query.depart_on.iso8601,
          return_at: query.return_on&.iso8601, one_way: !query.round_trip?, direct: query.max_stops == 0,
          currency: query.currency.downcase, market: options[:market], sorting: "price", limit: 100 }
      end

      # The platform quotes one adult, so the total for a group is an estimate.
      def flight_offer(ticket, currency, query)
        legs = [leg(ticket["origin_airport"], ticket["destination_airport"], ticket["departure_at"],
                    ticket["duration_to"], ticket["transfers"], ticket["airline"], ticket["flight_number"])]
        if query.round_trip?
          legs << leg(ticket["destination_airport"], ticket["origin_airport"], ticket["return_at"],
                      ticket["duration_back"], ticket["return_transfers"], nil, nil)
        end
        FlightOffer.new(provider: name, price: Money.of(ticket.fetch("price"), currency) * query.seats,
                        legs: legs, mode: :cached, estimated: query.seats > 1 || query.infants.positive?,
                        booking_url: ticket["link"] && "#{SITE}#{ticket["link"]}")
      end

      def leg(origin, destination, departs_at, duration, stops, airline, number)
        departs_at = local_time(departs_at)
        stops = stops.to_i
        first = Segment.new(airline_code: airline, flight_number: number && "#{airline}#{number}", origin: origin,
                            destination: stops.zero? ? destination : nil, departs_at: departs_at)
        Leg.new(origin: origin, destination: destination, departs_at: departs_at, duration_minutes: duration,
                stops: stops, segments: [first])
      end
    end
  end
end
