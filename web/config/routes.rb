Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  root "flights#index"
  get "flights", to: "flights#index"
  get "flights/results", to: "flights#results"
  get "airports", to: "airports#index"
end
