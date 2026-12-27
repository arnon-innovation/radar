# The return flights that go with one outbound flight of a search, each with the price of the whole trip.
class FlightReturns < FlightSearch
  attribute :outbound, :string

  validate :outbound_is_known

  def to_params = { **super, outbound: outbound }

  private

  def query = { **super, outbound: offer }

  # Taken from the results the person is looking at. Those are kept for as long as their prices can be trusted.
  def offer
    @offer ||= FlightSearch.new(attributes.except("outbound")).saved_outcome&.results&.find do |found|
      found.missing_return && found.id.present? && found.id == outbound
    end
  end

  def outbound_is_known
    errors.add(:base, "ผลค้นหานี้เก่าแล้ว กดค้นหาใหม่อีกครั้ง") if errors.empty? && offer.nil?
  end
end
