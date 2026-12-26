class AirportsController < ApplicationController
  def index
    text = params[:q].to_s.strip.first(60)
    airports = text.empty? ? [] : TravelRadar.directory.airports(text).first(8)
    render json: airports.map { |airport|
      { text: AirportLabel.text(airport), detail: [ airport.city, airport.country ].compact.join(", ") }
    }
  rescue TravelRadar::ProviderError
    head :bad_gateway
  end
end
