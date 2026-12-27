# frozen_string_literal: true

require_relative "lib/travel_radar/version"

Gem::Specification.new do |spec|
  spec.name = "travel_radar"
  spec.version = TravelRadar::VERSION
  spec.authors = ["Arnon Hongklay"]
  spec.summary = "Search flights and hotels across several travel platforms with one call."
  spec.description = "Queries Duffel, Travelpayouts (Aviasales), LiteAPI and SerpApi (Google Flights and " \
                     "Google Hotels) in parallel, normalizes the offers and compares their prices. Also lists " \
                     "airports, airlines and hotels from open data, without a key."
  spec.license = "MIT"
  spec.homepage = "https://github.com/arnon-innovation/radar"
  spec.required_ruby_version = ">= 3.2"
  spec.metadata = {
    "source_code_uri" => "https://github.com/arnon-innovation/radar/tree/master/travel_radar",
    "changelog_uri" => "https://github.com/arnon-innovation/radar/blob/master/travel_radar/CHANGELOG.md",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir.chdir(__dir__) { Dir["lib/**/*.rb", "README.md", "CHANGELOG.md", "LICENSE.txt"] }
  spec.require_paths = ["lib"]

  # Default gems until Ruby 3.4, bundled gems since.
  spec.add_dependency "bigdecimal", ">= 3.1"
  spec.add_dependency "csv", ">= 3.2"
end
