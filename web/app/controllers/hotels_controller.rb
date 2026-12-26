class HotelsController < ApplicationController
  include Searching

  private

  def search_class = HotelSearch
end
