# The booking sites of one hotel, for the same stay as the search that found it.
class HotelPrices < HotelSearch
  attribute :provider, :string
  attribute :hotel, :string

  validates :provider, inclusion: { in: ->(_) { TravelRadar.providers.keys.map(&:to_s) } }
  validates :hotel, format: { with: /\A[\w-]{1,200}\z/ }

  def to_params = { **super, provider: provider, hotel: hotel }

  private

  def query = { **super, hotel_ids: { provider.to_sym => hotel } }
  def center = {}
end
