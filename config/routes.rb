# frozen_string_literal: true

require "sidekiq/web"

Rails.application.routes.draw do
  # --- Authentication ------------------------------------------------------
  devise_for :users, controllers: {
    registrations: "users/registrations",
    sessions: "users/sessions",
    passwords: "users/passwords",
    omniauth_callbacks: "users/omniauth_callbacks"
  }

  # --- Public marketing shell ---------------------------------------------
  scope module: :public do
    root "pages#home"
    get "terms",   to: "pages#terms"
    get "privacy", to: "pages#privacy"
    get "agent-hook", to: "hooks#show", as: :agent_hook
    get "agent-statusline", to: "statuslines#show", as: :agent_statusline
    get "agent-skill", to: "skills#show", as: :agent_skill
  end

  # --- Signed-in application ----------------------------------------------
  get "dashboard", to: "dashboard#show", as: :dashboard

  resources :tasks, only: %i[index show new create edit update destroy] do
    # Checking off is creating a completion; unchecking destroys it.
    resource :completion, only: %i[create destroy], module: :tasks
    # Pinning it in the priority list, and letting it back down.
    resource :priority, only: %i[create destroy], module: :tasks
    # Putting it off into the low priority list, and bringing it back.
    resource :low_priority, only: %i[create destroy], module: :tasks
    # What its row shows once opened, fetched when it is.
    resource :panel, only: :show, module: :tasks
    # Filing it under a project, from the picker in its row.
    resource :project, only: :update, module: :tasks
    # Dragging it up or down the list.
    resource :position, only: :update, module: :tasks
    # Handing it to Claude or Codex, which opens a new session on it.
    resource :handoff, only: :create, module: :tasks
  end

  resources :projects do
    # Keeping it off your dashboard, and letting it back on.
    resource :hiding, only: %i[create destroy], module: :projects
    # Keeping it to the team's admins, and handing it back to everybody.
    resource :restriction, only: %i[create destroy], module: :projects
  end

  # The team at a glance, and each person's list.
  resources :people, only: %i[index show]

  # How much of their agents' weekly limits each person has used.
  get "usage", to: "usage#index", as: :usage

  # The masthead's menu as a page, for the iOS app's last tab.
  resource :menu, only: :show

  # The page that sets up the hooks, and rotates the inbox token they use.
  resource :connection, only: %i[show update]

  namespace :slack do
    # Linking your own Slack, so a 📌 on a message makes it a task.
    resource :connection, only: %i[create destroy] do
      get :callback
    end

    # Slack posts reactions here. No session, no CSRF, signature verified
    # instead — see Slack::EventsController.
    resources :events, only: :create
  end

  # Other tools push tasks in here. Bearer token, no session, no CSRF — see
  # Inbox::TasksController.
  namespace :inbox do
    resources :tasks, only: :create
    # What an agent's session used, sent by the same hook. See
    # Inbox::UsagesController.
    resource :usage, only: :create
  end

  # Claude, ChatGPT and Codex ask what you got done here. Bearer token, no
  # session, no CSRF — see McpController.
  resource :mcp, only: %i[show create], controller: :mcp

  # How those apps get that token: they read the two documents, register,
  # send you to the consent page, and trade its code in. See OauthGrant.
  get ".well-known/oauth-protected-resource(/mcp)", to: "oauth/metadata#protected_resource", as: :oauth_protected_resource
  get ".well-known/oauth-authorization-server", to: "oauth/metadata#authorization_server"

  scope :oauth, module: :oauth, as: :oauth do
    get "authorize", to: "authorizations#new", as: :authorize
    post "authorize", to: "authorizations#create"
    post "register", to: "clients#create", as: :register
    post "token", to: "tokens#create", as: :token
    # Disconnecting an app, from the connections page.
    resources :grants, only: :destroy
  end

  resources :teams, only: %i[new create edit update destroy] do
    resource :switch, only: :create, module: :teams, as: :switch
    resources :members, only: %i[index update destroy], module: :teams
    resources :invitations, only: %i[index create destroy], module: :teams
    resource :leave, only: :create, module: :teams, as: :leave
  end

  # Public invitation acceptance. Reached from an email, so it must work for a
  # signed-out user and for one who does not yet have an account.
  resources :invitations, only: :show, param: :token do
    member { post :accept }
  end

  # --- Account -------------------------------------------------------------
  resource :account, only: %i[show update destroy], controller: :account do
    get :confirm_delete
    # Connecting Google is the OmniAuth request route above, reached while
    # signed in; only disconnecting needs a route of its own.
    delete :google, action: :disconnect_google
  end

  # --- Billing -------------------------------------------------------------
  namespace :billing do
    resource :subscription, only: %i[show], controller: :subscriptions do
      post :checkout
      post :portal
    end
    get "checkout/success", to: "subscriptions#checkout_success", as: :checkout_success
    get "checkout/cancel",  to: "subscriptions#checkout_cancel",  as: :checkout_cancel

    # Stripe posts here. No authentication, no CSRF, signature verified instead.
    post "webhooks", to: "webhooks#create"
  end

  # --- Platform administration --------------------------------------------
  namespace :admin do
    root "dashboard#show"
    resources :users, only: %i[index show]
    resources :teams, only: %i[index show]
    resources :subscriptions, only: :index
    resources :impersonations, only: :create
    delete "impersonations", to: "impersonations#destroy", as: :stop_impersonation

    # Sidekiq's UI sits behind the same admin gate as everything else here.
    mount Sidekiq::Web => "/sidekiq"
  end

  # --- Design system --------------------------------------------------------
  # Open in development and test; platform admins only in production. The
  # controller decides, not the router, so the route is the same everywhere and
  # `rails routes` tells the truth in every environment.
  get "styleguide", to: "styleguide#show"

  # --- Development-only -----------------------------------------------------
  mount LetterOpenerWeb::Engine, at: "/dev/letter_opener" if Rails.env.development?

  # --- Health --------------------------------------------------------------
  get "up" => "rails/health#show", as: :rails_health_check

  # --- Web app manifest ------------------------------------------------------
  # Name, icon and colours for "Add to Home Screen". No service worker: the app
  # is not offline-capable and should not pretend to be.
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
end
