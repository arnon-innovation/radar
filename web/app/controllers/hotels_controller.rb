class HotelsController < ApplicationController
  include Searching

  # Costs a search for each hotel, so it runs only when someone asks for it.
  def prices = answer(HotelPrices)

  private

  def search_class = HotelSearch
end
