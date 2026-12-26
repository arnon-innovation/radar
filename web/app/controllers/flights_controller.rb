class FlightsController < ApplicationController
  include Searching

  private

  def search_class = FlightSearch
end
