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
    key = [ self.class.name, query.to_json ]
    saved = Rails.cache.read(key)
    return Outcome.new(**saved) if saved

    LiveSearch.spend!
    found = { results: ask, searched_at: Time.current }
    results = found[:results]
    Rails.cache.write(key, found, expires_in: results.complete? ? 30.minutes : 5.minutes) unless results.failed?
    Outcome.new(**found)
  end

  private

  def check_day(name, day, missing: nil, past: nil)
    return missing && errors.add(name, missing) unless day

    errors.add(name, past) if past && day < Date.current
    errors.add(name, "ค้นล่วงหน้าได้ไม่เกิน 11 เดือน") if day > Date.current + LAST_DAY
  end
end
