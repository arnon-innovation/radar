# What was typed in a search form, and the offers for it. The class that includes this gives #query, the arguments for the
# gem, and #ask, which sends them.
module PlatformSearch
  extend ActiveSupport::Concern

  CURRENCY = "THB".freeze
  LAST_DAY = 330.days # airlines sell about eleven months ahead

  Outcome = Data.define(:results, :searched_at)

  included do
    include ActiveModel::Model
    include ActiveModel::Attributes
  end

  # Raises LiveSearch::LimitReached, or TravelRadar::ConfigurationError when no platform has a key.
  def outcome
    saved = saved_outcome
    return saved if saved

    LiveSearch.spend!
    found = { results: ask, searched_at: Time.current }
    results = found[:results]
    Rails.cache.write(cache_key, found, expires_in: results.complete? ? 30.minutes : 5.minutes) unless results.failed?
    Outcome.new(**found)
  end

  # nil when this was not searched lately.
  def saved_outcome = Rails.cache.read(cache_key)&.then { |saved| Outcome.new(**saved) }

  private

  def cache_key = [ self.class.name, query.to_json ]

  # The ages are typed in one field, such as "5, 8". nil when that is not a list of ages.
  def children_ages
    ages = children.to_s.tr("๐-๙", "0-9").split(/[\s,]+/).reject(&:empty?)
    ages.map(&:to_i) if ages.all? { |age| age.match?(/\A\d{1,2}\z/) && age.to_i < 18 }
  end

  def children_text = children_ages.join(", ").presence

  # The block adds what else can be wrong, once the ages are known.
  def check_children
    return errors.add(:children, "ใส่อายุ 0 ถึง 17 คั่นด้วยจุลภาค เช่น 5, 8") if children_ages.nil?

    yield children_ages if adults
  end

  def check_day(name, day, missing: nil, past: nil)
    return missing && errors.add(name, missing) unless day

    errors.add(name, past) if past && day < Date.current
    errors.add(name, "ค้นล่วงหน้าได้ไม่เกิน 11 เดือน") if day > Date.current + LAST_DAY
  end
end
