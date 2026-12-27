class HotelSearch
  include PlatformSearch

  MOST_NIGHTS = 30
  MOST_CHILDREN = 6
  RADIUS = 3_000..20_000 # meters

  attribute :place, :string
  attribute :check_in, :date
  attribute :check_out, :date
  attribute :adults, :integer, default: 2
  attribute :children, :string

  validate :place_is_given, :dates_are_possible, :children_fit
  validates :adults, inclusion: { in: 1..6, message: "ผู้เข้าพักต้องเป็น 1 ถึง 6 คน" }

  def nights = (check_out - check_in).to_i

  # The same search as a link.
  def to_params
    { place: place.squish, check_in: check_in.iso8601, check_out: check_out.iso8601, adults: adults,
      children: children_text }.compact
  end

  private

  def query
    { city: place.squish.downcase, check_in: check_in, check_out: check_out, adults: adults,
      children_ages: children_ages, nationality: "TH", currency: CURRENCY }
  end

  def ask = TravelRadar.hotels(**query, **center)

  # LiteAPI does not know Thai names, so it gets the coordinates of the place. Without them it is skipped, and the other
  # platforms still answer.
  def center
    return {} unless TravelRadar.configuration.active_providers.any? { |provider| provider.name == :liteapi }

    found = TravelRadar.directory.place(place.squish) or return {}
    { latitude: found.latitude, longitude: found.longitude, radius: found.radius.clamp(RADIUS) }
  rescue TravelRadar::ProviderError
    {}
  end

  def children_fit
    check_children { |ages| errors.add(:children, "เด็กได้ไม่เกิน #{MOST_CHILDREN} คน") if ages.size > MOST_CHILDREN }
  end

  def place_is_given
    return errors.add(:place, "ใส่เมืองหรือย่าน") if place.blank?

    errors.add(:place, "ชื่อยาวเกินไป") if place.size > 80
  end

  def dates_are_possible
    check_day(:check_in, check_in, missing: "ใส่วันเช็กอิน", past: "วันเช็กอินผ่านมาแล้ว")
    check_day(:check_out, check_out, missing: "ใส่วันเช็กเอาต์")
    return unless check_in && check_out

    errors.add(:check_out, "วันเช็กเอาต์ต้องหลังวันเช็กอิน") if check_out <= check_in
    errors.add(:check_out, "พักได้ไม่เกิน #{MOST_NIGHTS} คืน") if nights > MOST_NIGHTS
  end
end
