# The keys come from the environment: SERPAPI_API_KEY, LITEAPI_API_KEY, DUFFEL_ACCESS_TOKEN,
# TRAVELPAYOUTS_TOKEN.
TravelRadar.configure do |config|
  config.cache_dir = Rails.root.join("storage/travel_radar").to_s
  config.language = "th"
  config.provider :serpapi, gl: "th" # prices as seen from Thailand
end
