# frozen_string_literal: true

require_relative "travel_radar/version"
require_relative "travel_radar/errors"
require_relative "travel_radar/models"
require_relative "travel_radar/queries"
require_relative "travel_radar/http"
require_relative "travel_radar/file_cache"
require_relative "travel_radar/directory"
require_relative "travel_radar/provider"
require_relative "travel_radar/providers/duffel"
require_relative "travel_radar/providers/travelpayouts"
require_relative "travel_radar/providers/liteapi"
require_relative "travel_radar/providers/serpapi"
require_relative "travel_radar/configuration"
require_relative "travel_radar/results"
require_relative "travel_radar/search"

# Search flights and hotels across several travel platforms with one call.
#
#   TravelRadar.flights(from: "BKK", to: "NRT", depart_on: "2027-02-01", currency: "THB").cheapest
#   TravelRadar.hotels(city: "Bangkok", country: "TH", check_in: "2027-02-01", check_out: "2027-02-03").groups
module TravelRadar
  @providers = { duffel: Providers::Duffel, travelpayouts: Providers::Travelpayouts,
                 liteapi: Providers::LiteAPI, serpapi: Providers::SerpApi }

  class << self
    attr_reader :providers

    # Adds a platform of your own: a subclass of TravelRadar::Provider.
    def register_provider(name, klass) = providers[name] = klass

    def configuration = @configuration ||= Configuration.new
    def configure = yield(configuration)

    # Takes the arguments of FlightQuery and returns Results.
    def flights(**query) = Search.new(configuration).flights(FlightQuery.new(**query))

    # Takes the arguments of HotelQuery and returns Results.
    def hotels(**query) = Search.new(configuration).hotels(HotelQuery.new(**query))

    # Airports, airlines and hotels from open data: no key needed, no prices.
    def directory = @directory ||= Directory.new(cache_dir: configuration.cache_dir, language: configuration.language)
  end
end
