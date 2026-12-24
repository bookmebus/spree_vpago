Spree::Core::Engine.add_routes do
  # Add your extension routes here

  namespace :mini_app do
    # ACLEDA calls POST /mini_app/acleda with { phone, first_name, last_name }
    # and receives a session-based miniAppUrl.
    resources :acleda, only: [:create], controller: 'acledas'

    # Wing Mini App WebView entry. Wing opens GET /mini_app/wing cold and the page
    # itself authenticates via getProfile.
    resource :wing, only: %i[show create], controller: 'wings' do
      # Wing's settlement webhook: #callback verifies the payment via PaymentFinder and
      # queues PaymentProcessorJob to complete the order unless it is already paid.
      post :callback, on: :collection
    end
  end

  resource :vpago_payments do
    collection do
      get :checkout
      get :processing
      get :success

      match :check_transaction, via: %i[get]
      match :process_payment, via: %i[get post]
      match :true_money_process_payment, via: %i[get post]
    end
  end

  # Saved accounts and cards: the link page the app opens, and the gateway's callback.
  resource :vpago_payment_sources, only: [] do
    collection do
      get :link
      get :link_status
      get :link_success
      post :callback
    end
  end

  namespace :api, defaults: { format: 'json' } do
    namespace :v2 do
      namespace :storefront do
        namespace :account do
          resources :payment_sources, only: %i[index create update destroy] do
            post :renew, on: :member
            post :confirm, on: :collection
          end
        end
      end
    end
  end

  resource :vpago_orders do
    collection do
      get :processing
      get :success

      match :process_order, via: %i[get post]
    end
  end

  namespace :admin do
    resources :payment_wing_sdk_queriers, only: [:show]
    resources :payment_wing_sdk_checkers, only: [:update]
    resources :payment_wing_sdk_markers, only: [:update]

    resources :payment_payway_queriers, only: [:show]
    resources :payment_payway_checkers
    resources :payment_payway_markers

    resources :payment_acleda_v2_queriers, only: [:show]
    resources :payment_acleda_v2_checkers, only: [:update]

    resources :payment_vattanac_queriers, only: [:show]
    resources :payment_vattanac_checkers, only: [:update]

    resources :products do
      resources :payout_profile_products
    end

    resources :orders do
      resources :payouts
    end

    resources :shipping_methods do
      resources :payout_profile_shipping_methods
    end

    resources :payout_profiles do
      member do
        post :verify_with_bank
      end
    end

    resources :suspicious_orders, only: [:index] do
      member do
        get :payments
        post 'payments/:payment_number/check_transaction', action: :check_transaction, as: :check_transaction
      end
    end
  end
end
