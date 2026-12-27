module ApplicationHelper
  PLATFORMS = {
    "flights" => { serpapi: "Google Flights", travelpayouts: "Aviasales", duffel: "Duffel" },
    "hotels" => { serpapi: "Google Hotels", liteapi: "LiteAPI" }
  }.freeze

  # Sells to partners only: it has no page to send people to and cannot be asked about one hotel.
  PARTNERS_ONLY = %i[liteapi].freeze

  def partners_only?(offer) = PARTNERS_ONLY.include?(offer.provider)

  def platform(name) = PLATFORMS.dig(controller_name, name) || name.to_s

  def baht(money)
    return money.to_s unless money.currency == "THB"

    "฿#{number_with_delimiter((money.amount % 1).zero? ? money.amount.to_i : format("%.2f", money.amount))}"
  end

  def duration(minutes) = minutes && "#{minutes / 60} ชม. #{minutes % 60} นาที"

  def stops(leg)
    return "บินตรง" if leg.stops.zero?

    via = leg.segments[0...-1].map(&:destination)
    "ต่อ #{leg.stops} ครั้ง#{" ที่ #{via.join(", ")}" if via.any?}"
  end

  # Days after departure, by the calendars of the two airports.
  def days_later(leg)
    return if leg.arrives_at.nil?

    days = (Date.parse(leg.arrives_at[0, 10]) - Date.parse(leg.departs_at[0, 10])).to_i
    format("%+d วัน", days) unless days.zero?
  end

  def problem_with(error)
    case error
    when TravelRadar::AuthenticationError then "คีย์ใช้ไม่ได้"
    when TravelRadar::RateLimitError then "โควตาหมดหรือค้นถี่เกินไป"
    when TravelRadar::TimeoutError then "ตอบช้าเกินไป"
    else "ตอบผิดพลาด"
    end
  end

  # nil unless it is a web address: these come from other platforms.
  def outside_link(text, url)
    return unless url.to_s.match?(%r{\Ahttps?://}i)

    link_to(text, url, class: "button", target: "_blank", rel: "noopener noreferrer")
  end

  def rental?(offer) = offer.property_type == "vacation rental"

  # Where to book, or else the hotel's own site. A rental has none: its site is the one that lets it, such as agoda.com.
  def hotel_link(offer)
    site = offer.website.to_s[%r{\Ahttps?://(?:www\.)?([^/:?#]+)}i, 1]
    outside_link("ดูที่ #{offer.seller}", offer.booking_url) ||
      outside_link(rental?(offer) ? "ดูที่ #{site}" : "เว็บไซต์ที่พัก", offer.website)
  end

  # The search for the booking sites of a hotel, or nil when they are known already.
  def prices_of(group, search)
    offer = group.offers.reject { |found| partners_only?(found) }.first
    return if offer.nil? || offer.booking_url || offer.hotel_id.nil?

    prices = HotelPrices.new(search.to_params.merge(provider: offer.provider.to_s, hotel: offer.hotel_id))
    prices if prices.valid?
  end

  # LiteAPI is asked by coordinates. nil when it has no key or failed, which is shown elsewhere.
  def liteapi_note(results)
    case results.statuses[:liteapi]
    when :skipped then "ไม่ได้ค้น LiteAPI เพราะหาตำแหน่งของเมืองนี้ไม่ได้"
    when :ok
      safe_join([ "ตำแหน่งที่ใช้ค้น LiteAPI จาก ",
                  link_to("© OpenStreetMap contributors", "https://www.openstreetmap.org/copyright", target: "_blank", rel: "noopener noreferrer") ])
    end
  end

  # Platforms rate from 0 to 5 or from 0 to 10. This puts them in one order.
  def rating_share(offer) = offer.rating && (offer.rating.to_f / (offer.rating_scale || 5)).round(3)

  # Tokens are long and hold characters that an id may not have.
  def returns_frame(offer) = "returns_#{Digest::SHA256.hexdigest(offer.id)[0, 12]}"

  def problems(results) = results.errors.map { |name, error| "#{platform(name)} #{problem_with(error)}" }.join(", ")
end
