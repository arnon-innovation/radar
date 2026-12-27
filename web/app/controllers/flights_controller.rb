class FlightsController < ApplicationController
  include Searching

  # Costs a search for each outbound flight, so it runs only when someone asks for it.
  def returns = answer(FlightReturns)

  private

  def search_class = FlightSearch
end
