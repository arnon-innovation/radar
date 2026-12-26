# frozen_string_literal: true

# Runs three real searches (one way, round trip, hotel) with the keys in .env or the environment, and lists
# the fields each platform left empty. Uses the quota of the platforms: ruby script/live_check.rb
$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "travel_radar"

env = ENV.to_h
file = File.expand_path("../.env", __dir__)
if File.exist?(file)
  File.foreach(file) do |line|
    key, value = line.strip.split("=", 2)
    env[key] = value.strip.delete("\"'") if value && !key.start_with?("#") && !value.strip.empty?
  end
end

configuration = TravelRadar::Configuration.new(env: env)
abort "No keys yet. Fill in #{file}" if configuration.active_providers.empty?

search = TravelRadar::Search.new(configuration)
depart = Date.today + 45
trip = { from: "BKK", to: "NRT", depart_on: depart, currency: "THB" }
stay = { city: "Bangkok", country: "TH", check_in: depart, check_out: depart + 2, currency: "THB" }

{ "one way" => -> { search.flights(TravelRadar::FlightQuery.new(**trip)) },
  "round trip" => -> { search.flights(TravelRadar::FlightQuery.new(**trip, return_on: depart + 7)) },
  "hotel" => -> { search.hotels(TravelRadar::HotelQuery.new(**stay)) } }.each do |title, run|
  puts "", "== #{title}"
  results = run.call
  results.statuses.each do |name, status|
    offers = results.select { |offer| offer.provider == name }
    puts "#{name}: #{status}, #{offers.size} offers #{results.errors[name]&.message || results.skipped[name]}"
    offers.first(2).each { |offer| puts "  #{offer.to_json}" }
    empty = offers.flat_map { |offer| offer.to_h.select { |_, value| value.nil? }.keys }.tally
    puts "  empty fields: #{empty}" if empty.any?
  end
  shared = results.groups.count { |group| group.providers.size > 1 }
  puts "groups: #{results.groups.size}, sold by several platforms: #{shared}"
rescue TravelRadar::ConfigurationError => e
  puts "skipped: #{e.message}"
end
