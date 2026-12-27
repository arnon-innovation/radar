class FlightSearch
  include PlatformSearch

  CABINS = { "economy" => "ชั้นประหยัด", "premium_economy" => "ประหยัดพรีเมียม", "business" => "ธุรกิจ",
             "first" => "ชั้นหนึ่ง" }.freeze

  attribute :from, :string
  attribute :to, :string
  attribute :depart_on, :date
  attribute :return_on, :date
  attribute :adults, :integer, default: 1
  attribute :children, :string
  attribute :cabin, :string, default: "economy"

  validate :airports_are_known, :dates_are_possible, :passengers_fit
  validates :adults, inclusion: { in: 1..9, message: "ผู้โดยสารต้องเป็น 1 ถึง 9 คน" }
  validates :cabin, inclusion: { in: CABINS.keys, message: "ไม่มีชั้นโดยสารนี้" }

  def origin = @origin ||= AirportLabel.find(from)
  def destination = @destination ||= AirportLabel.find(to)

  # The same search as a link, with the airports it was understood as.
  def to_params
    { from: AirportLabel.text(origin), to: AirportLabel.text(destination), depart_on: depart_on.iso8601,
      return_on: return_on&.iso8601, adults: adults, children: children_text, cabin: cabin }.compact
  end

  private

  def query
    { from: origin.iata_code, to: destination.iata_code, depart_on: depart_on, return_on: return_on, adults: adults,
      children_ages: children_ages, cabin: cabin.to_sym, currency: CURRENCY }
  end

  def ask = TravelRadar.flights(**query)

  def airports_are_known
    errors.add(:from, from.blank? ? "ใส่ต้นทาง" : "ไม่พบสนามบิน “#{from}”") unless origin
    errors.add(:to, to.blank? ? "ใส่ปลายทาง" : "ไม่พบสนามบิน “#{to}”") unless destination
    errors.add(:to, "ปลายทางต้องไม่ใช่สนามบินเดียวกับต้นทาง") if origin && origin == destination
  end

  def passengers_fit
    check_children do |ages|
      errors.add(:children, "รวมทุกคนได้ไม่เกิน 9 คน") if adults + ages.size > 9
      errors.add(:children, "เด็กต่ำกว่า 2 ปีต้องไม่เกินจำนวนผู้ใหญ่") if ages.count { |age| age < 2 } > adults
    end
  end

  def dates_are_possible
    check_day(:depart_on, depart_on, missing: "ใส่วันไป", past: "วันไปผ่านมาแล้ว")
    check_day(:return_on, return_on)
    errors.add(:return_on, "วันกลับต้องไม่ก่อนวันไป") if depart_on && return_on && return_on < depart_on
  end
end
