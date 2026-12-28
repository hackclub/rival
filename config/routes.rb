Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  root "pages#home"

  # Hack Club Auth sign-in.
  # Sign in with Hack Club Auth.
  get "auth/login" => "auth#login", as: :login
  get "auth/callback" => "auth#callback", as: :auth_callback
  delete "auth/logout" => "auth#logout", as: :logout

  # Signed-in area (layouts/dashboard).
  # Everything about a project happens in a popup on /projects.
  resources :projects, only: %i[ index create update destroy ] do
    patch :ship, on: :member
  end
  get "shop" => "shop#index", as: :shop
  get "standings" => "standings#show", as: :standings
  resource :streak, only: :show
  resource :goal, only: %i[ update destroy ]
  resource :lock_in, only: :create
  resource :time_zone, only: :update
  # Mr. P not @mentioning (or DMing) them in Slack, from a quiet line on Standings.
  resource :slack_mute, only: :update
  resources :orders, only: :create do
    patch :cancel, on: :member
  end
  resource :onboarding, only: :update

  # Linking Hackatime (not a way to sign in).
  get "hackatime/link" => "hackatime_links#new", as: :new_hackatime_link
  get "hackatime/callback" => "hackatime_links#callback", as: :hackatime_callback
  # The Hackatime project picker in a project's popup (a lazy Turbo frame).
  get "hackatime/projects" => "hackatime_projects#index", as: :hackatime_projects

  # The Fraud Squad's decisions, from Telescreen (signed).
  post "integrations/robert/webhook" => "robert_webhooks#create", as: :robert_webhook

  namespace :admin do
    root "dashboard#index"
    resources :users, only: %i[ index show ] do
      post :promote, on: :member
      patch :reviewer, on: :member # make them a reviewer, or stop
      patch :mute_shoutouts, on: :member # on or off, for anyone who'd rather not be named in #rival
      patch :ban, on: :member
      patch :unban, on: :member
      resources :pawn_transactions, only: :create # adding or taking away pawns
    end
    resources :shop_items, except: :show
    resources :projects, only: %i[ index show ]
    # Reviewers (not only admins) can see and review ships.
    resources :ships, only: %i[ index show ] do
      member do
        get :trust
        patch "flags/:flag_id/dismiss", action: :dismiss_flag, as: :dismiss_flag
        patch :send_to_fraud
        patch :approve
        patch :request_changes
        patch :reject
      end
    end
    resources :shoutouts, only: :index
    resources :reviews, only: :index # every decision reviewers made on ships
    resource :stats, only: :show
    resources :orders, only: :index do
      member do
        patch :approve
        patch :reject
      end
    end
  end
end
