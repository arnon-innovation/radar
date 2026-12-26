module ApplicationHelper
  PLATFORMS = { serpapi: "Google Flights", travelpayouts: "Aviasales", duffel: "Duffel" }.freeze

  def platform(name) = PLATFORMS.fetch(name, name.to_s)

  def baht(money)
    return money.to_s unless money.currency == "THB"

    "฿#{number_with_delimiter(money.amount.frac.zero? ? money.amount.to_i : format("%.2f", money.amount))}"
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

  # The address comes from another platform.
  def booking_link(offer)
    return unless offer.booking_url.to_s.match?(%r{\Ahttps://}i)

    link_to("ดูที่ #{platform(offer.provider)}", offer.booking_url, class: "button", target: "_blank", rel: "noopener noreferrer")
  end
end
