Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  resource :session, only: %i[new create destroy]
  resources :trading_journals, only: %i[index new create show update] do
    resources :journal_entries, only: :create
  end
  resources :journal_entries, only: %i[update destroy] do
    post :move, on: :member
  end
  get "journal_images/:id", to: "journal_images#show", as: :journal_image
  delete "journal_entries/:entry_id/images/:id", to: "journal_images#destroy", as: :journal_entry_image
  post "journal_entries/:entry_id/charts", to: "journal_charts#create", as: :journal_entry_charts
  get "journal_entries/:entry_id/charts", to: "journal_charts#show"
  resource :collection, only: %i[create]
  resources :leader_selections, only: %i[create]
  get "sector_stocks", to: "sector_stocks#index", as: :sector_stocks
  get "sector_stocks/:sector_id", to: "sector_stocks#show", as: :sector_stock
  get "weekly_sector_stocks", to: "weekly_sector_stocks#index", as: :weekly_sector_stocks
  post "weekly_sector_stocks/collection", to: "weekly_sector_stocks#collect", as: :weekly_chart_collection
  get "weekly_sector_stocks/chart/:stock_id", to: "weekly_sector_stocks#chart", as: :technical_stock_chart
  get "weekly_sector_stocks/:sector_id", to: "weekly_sector_stocks#show", as: :weekly_sector_stock
  resources :stocks, only: [] do
    resource :sector_assignment, only: %i[update]
  end

  get "global_market", to: "global_market#index", as: :global_market
  get "market_overview", to: "market_overview#index", as: :market_overview
  get "closing_bet/:date", to: "closing_bet_reports#show", as: :closing_bet_report, constraints: { date: /\d{4}-\d{2}-\d{2}/ }

  root "dashboard#index"
end
