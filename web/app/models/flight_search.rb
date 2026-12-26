# What was typed in the search form, and the offers for it.
class FlightSearch
  include ActiveModel::Model
  include ActiveModel::Attributes

  CURRENCY = "THB".freeze
  CABINS = { "economy" => "ชั้นประหยัด", "premium_economy" => "ประหยัดพรีเมียม", "business" => "ธุรกิจ",
             "first" => "ชั้นหนึ่ง" }.freeze
  LAST_DAY = 330.days # airlines sell about eleven months ahead

  Outcome = Data.define(:results, :searched_at)

  attribute :from, :string
  attribute :to, :string
  attribute :depart_on, :date
  attribute :return_on, :date
  attribute :adults, :integer, default: 1
  attribute :cabin, :string, default: "economy"

  validate :airports_are_known, :dates_are_possible
  validates :adults, inclusion: { in: 1..9, message: "ผู้โดยสารต้องเป็น 1 ถึง 9 คน" }
  validates :cabin, inclusion: { in: CABINS.keys, message: "ไม่มีชั้นโดยสารนี้" }

  def origin = @origin ||= AirportLabel.find(from)
  def destination = @destination ||= AirportLabel.find(to)

  # The same search as a link, with the airports it was understood as.
  def to_params
    { from: AirportLabel.text(origin), to: AirportLabel.text(destination), depart_on: depart_on.iso8601,
      return_on: return_on&.iso8601, adults: adults, cabin: cabin }.compact
  end

  # Raises LiveSearch::LimitReached, or TravelRadar::ConfigurationError when no platform has a key.
  def outcome
    key = [ "flights/1", query.to_a.join("/") ]
    saved = Rails.cache.read(key)
    return Outcome.new(**saved) if saved

    LiveSearch.spend!
    found = { results: TravelRadar.flights(**query), searched_at: Time.current }
    results = found[:results]
    Rails.cache.write(key, found, expires_in: results.complete? ? 30.minutes : 5.minutes) unless results.failed?
    Outcome.new(**found)
  end

  private

  def query
    { from: origin.iata_code, to: destination.iata_code, depart_on: depart_on, return_on: return_on, adults: adults,
      cabin: cabin.to_sym, currency: CURRENCY }
  end

  def airports_are_known
    errors.add(:from, from.blank? ? "ใส่ต้นทาง" : "ไม่พบสนามบิน “#{from}”") unless origin
    errors.add(:to, to.blank? ? "ใส่ปลายทาง" : "ไม่พบสนามบิน “#{to}”") unless destination
    errors.add(:to, "ปลายทางต้องไม่ใช่สนามบินเดียวกับต้นทาง") if origin && origin == destination
  end

  def dates_are_possible
    return errors.add(:depart_on, "ใส่วันไป") unless depart_on

    errors.add(:depart_on, "วันไปผ่านมาแล้ว") if depart_on < Date.current
    errors.add(:depart_on, "ค้นล่วงหน้าได้ไม่เกิน 11 เดือน") if depart_on > Date.current + LAST_DAY
    return unless return_on

    errors.add(:return_on, "วันกลับต้องไม่ก่อนวันไป") if return_on < depart_on
    errors.add(:return_on, "ค้นล่วงหน้าได้ไม่เกิน 11 เดือน") if return_on > Date.current + LAST_DAY
  end
end
