# frozen_string_literal: true

module TravelRadar
  module Providers
    # Bookable hotel rates. https://docs.liteapi.travel/reference/post_hotels-rates
    class LiteAPI < Provider
      BASE_URL = "https://api.liteapi.travel/v3.0"
      env_key "LITEAPI_API_KEY"

      def hotels(query)
        skip!("cannot be asked for one hotel yet") if query.hotel_ids.any?
        skip!("needs country together with city") unless query.coordinates? || query.country

        answer = http.post(url("/hotels/rates"), headers: { "X-API-Key" => api_key }, body: body(query))
        return [] if answer.nil?

        details = answer.fetch("hotels", []).to_h { |hotel| [hotel["id"], hotel] }
        mode = answer["sandbox"] ? :test : :live
        answer.fetch("data").filter_map do |hotel|
          room = cheapest_public_room(hotel) or next
          hotel_offer(hotel["hotelId"], room, details.fetch(hotel["hotelId"], {}), mode, query.nights)
        end
      end

      private

      def body(query)
        place = if query.coordinates?
                  { latitude: query.latitude, longitude: query.longitude, radius: query.radius }
                else
                  { cityName: query.city, countryCode: query.country }
                end
        place.merge(checkin: query.check_in.iso8601, checkout: query.check_out.iso8601, currency: query.currency,
                    guestNationality: query.nationality, limit: options.fetch(:limit, 100), maxRatesPerHotel: 5,
                    includeHotelData: true, timeout: (@timeout - 3).clamp(2, 20).to_i,
                    occupancies: query.rooms.map { |r| { adults: r[:adults], children: r[:children_ages] } }).compact
      end

      # "package" rates may not be shown to the public on their own.
      def cheapest_public_room(hotel)
        hotel.fetch("roomTypes").reject { |room| room["rateType"] == "package" }
             .min_by { |room| room.fetch("offerRetailRate").fetch("amount") }
      end

      def hotel_offer(hotel_id, room, details, mode, nights)
        rates = room.fetch("rates")
        HotelOffer.new(provider: name, id: room["offerId"], hotel_id: hotel_id, name: details["name"] || hotel_id,
                       seller: "LiteAPI", mode: mode, nights: nights, price: money(room.fetch("offerRetailRate")),
                       suggested_price: money(room["suggestedSellingPrice"]), pay_at_property: extra_fees(rates),
                       address: details["address"], latitude: details["latitude"], longitude: details["longitude"],
                       stars: details["stars"], rating: details["rating"], rating_scale: details["rating"] && 10,
                       review_count: details["review_count"], room_name: rates.map { |r| r["name"] }.uniq.join(" + "),
                       board: rates.first["boardName"], image_url: details["main_photo"],
                       refundable: rates.all? { |r| r.dig("cancellationPolicies", "refundableTag") == "RFN" })
      end

      # Fees paid at the hotel, not in the price. They can be in the local currency, so they are kept per currency.
      def extra_fees(rates)
        fees = rates.flat_map { |rate| rate.dig("retailRate", "taxesAndFees") || [] }
                    .reject { |fee| fee["included"] }.map { |fee| money(fee) }
        fees.group_by(&:currency).map { |currency, list| Money.of(list.sum(&:amount), currency) }
      end

      def money(value) = value && value["amount"] && Money.of(value["amount"], value["currency"])
    end
  end
end
