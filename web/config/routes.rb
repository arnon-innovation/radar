Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  get "flights", to: "flights#index"
  get "flights/results", to: "flights#results"
  get "flights/returns", to: "flights#returns"
  get "hotels", to: "hotels#index"
  get "hotels/results", to: "hotels#results"
  get "hotels/prices", to: "hotels#prices"
  root "flights#index"
  get "airports", to: "airports#index"
end
