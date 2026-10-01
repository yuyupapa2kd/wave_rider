Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  resource :session, only: %i[new create destroy]
  resource :collection, only: %i[create]
  resources :leader_selections, only: %i[create]
  get "sector_stocks", to: "sector_stocks#index", as: :sector_stocks
  get "sector_stocks/:sector_id", to: "sector_stocks#show", as: :sector_stock
  resources :stocks, only: [] do
    resource :sector_assignment, only: %i[update]
  end

  root "dashboard#index"
end
