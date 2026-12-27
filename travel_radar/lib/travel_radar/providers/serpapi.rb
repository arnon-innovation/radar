# frozen_string_literal: true

module TravelRadar
  module Providers
    # Google Flights and Google Hotels, read through SerpApi. A search by city gives the lowest price only for most
    # hotels: it names the booking site for vacation rentals, not for hotels. Asking for one hotel names the sites.
    # https://serpapi.com/google-flights-api and https://serpapi.com/google-hotels-api
    class SerpApi < Provider
      BASE_URL = "https://serpapi.com"
      CABINS = { economy: 1, premium_economy: 2, business: 3, first: 4 }.freeze
      NO_RESULTS = /hasn't returned any results/
      env_key "SERPAPI_API_KEY"

      def flights(query)
        answer = search(flight_params(query)) or return []
        google_url = answer.dig("search_metadata", "google_flights_url")
        found = answer.fetch("best_flights", []) + answer.fetch("other_flights", [])
        found.select { |flight| flight["price"] }.map { |flight| flight_offer(flight, query, google_url) }
      end

      def hotels(query)
        skip!("searches by city, not by coordinates") unless query.city
        skip!("searches one room at a time") if query.rooms.size > 1

        answer = search(hotel_params(query)) or return []
        return hotel_offers(answer, query) if query.hotel_ids.any?

        answer.fetch("properties", []).flat_map { |property| hotel_offers(property, query) }
      end

      private

      # nil when Google found nothing, which SerpApi reports as an error.
      def search(params)
        answer = http.get(url("/search.json"), params: { hl: "en", gl: options[:gl], **params, api_key: api_key })
        return answer unless answer["error"]
        return if answer["error"].match?(NO_RESULTS)

        raise ProviderError, answer["error"]
      end

      def flight_params(query)
        # Google counts passengers from 12 years as adults.
        children = query.children_ages.count { |age| age.between?(2, 11) }
        { engine: "google_flights", type: query.round_trip? ? 1 : 2, departure_id: query.from, arrival_id: query.to,
          outbound_date: query.depart_on.iso8601, return_date: query.return_on&.iso8601,
          travel_class: CABINS.fetch(query.cabin), stops: query.max_stops && (query.max_stops + 1),
          adults: query.seats - children, children: children, infants_on_lap: query.infants, currency: query.currency,
          departure_token: query.outbound&.id }
      end

      # For a round trip Google gives the full price but only the outbound flights. Asking again with the token of one of
      # them gives the return flights, again with the price of the whole trip.
      def flight_offer(flight, query, google_url)
        segments = flight.fetch("flights").map { |segment| segment(segment) }
        leg = Leg.new(origin: segments.first.origin, destination: segments.last.destination,
                      departs_at: segments.first.departs_at, arrives_at: segments.last.arrives_at,
                      duration_minutes: flight["total_duration"], stops: segments.size - 1, segments: segments)
        missing_return = query.round_trip? && query.outbound.nil?
        FlightOffer.new(provider: name, id: flight[missing_return ? "departure_token" : "booking_token"],
                        legs: [*query.outbound&.legs, leg], price: Money.of(flight["price"], query.currency),
                        missing_return: missing_return, booking_url: google_url)
      end

      def segment(segment)
        from, to = segment.values_at("departure_airport", "arrival_airport")
        number = segment["flight_number"]&.delete(" ")
        Segment.new(airline_code: number&.slice(0, 2), airline_name: segment["airline"], flight_number: number,
                    operating_airline: segment["plane_and_crew_by"], origin: from["id"], destination: to["id"], departs_at: local_time(from["time"]),
                    arrives_at: local_time(to["time"]), duration_minutes: segment["duration"])
      end

      def hotel_params(query)
        room = query.rooms.first
        ages = room[:children_ages].map { |age| [age, 1].max }
        { engine: "google_hotels", q: [query.city, query.country].compact.join(", "),
          check_in_date: query.check_in.iso8601, check_out_date: query.check_out.iso8601, adults: room[:adults],
          children: ages.size, children_ages: ages.any? ? ages.join(",") : nil, currency: query.currency,
          property_token: query.hotel_ids[name] }
      end

      # One offer per booking site when they are named. A search by city gives them as a rounded price per night, so the
      # total is an estimate, except for the site that has the lowest price: Google gives the total of that one.
      # The featured prices are advertisements. They often repeat a site of the list.
      def hotel_offers(property, query)
        lowest = property.dig("rate_per_night", "extracted_lowest")
        total = property.dig("total_rate", "extracted_lowest")
        sites = property.fetch("prices", []).map { |price| [price, false] } +
                property.fetch("featured_prices", []).map { |price| [price, true] }
        offers = sites.uniq { |price, _| price["source"] }.filter_map do |price, sponsored|
          nightly = price.dig("rate_per_night", "extracted_lowest") or next
          exact = price.dig("total_rate", "extracted_lowest") || (total if nightly == lowest)
          hotel_offer(property, query, seller: price["source"], refundable: price["free_cancellation"],
                                       price: Money.of(exact || (nightly * query.nights), query.currency),
                                       estimated: exact.nil? && query.nights > 1, booking_url: price["link"],
                                       sponsored: sponsored)
        end
        return offers if offers.any? || total.nil?

        [hotel_offer(property, query, seller: "Google Hotels", price: Money.of(total, query.currency))]
      end

      def hotel_offer(property, query, **attributes)
        HotelOffer.new(provider: name, hotel_id: property["property_token"], name: property.fetch("name"),
                       property_type: property["type"], website: property["link"], nights: query.nights, latitude: property.dig("gps_coordinates", "latitude"),
                       longitude: property.dig("gps_coordinates", "longitude"),
                       stars: property["extracted_hotel_class"], rating: property["overall_rating"],
                       rating_scale: property["overall_rating"] && 5, review_count: property["reviews"],
                       image_url: property.dig("images", 0, "thumbnail"), **attributes)
      end
    end
  end
end
