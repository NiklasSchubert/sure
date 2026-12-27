# Drawn first inside the api/v1 namespace, so a literal path here wins over an
# `:id` route in config/routes.rb.
resources :budgets, only: :update do
  resources :moves, only: :create, controller: "budget_moves"
end
resources :budget_copies, only: [ :index, :create ]
resources :budget_categories, only: :update do
  resource :rollover, only: :update, controller: "budget_rollovers"
end
resources :transfers, only: :update
resources :transfers, only: [ :create, :destroy ], controller: "transfer_changes" do
  resource :details, only: [ :show, :update ], controller: "transfer_details"
end
resource :exchange_rate, only: :show
resources :declared_bills, only: [ :show, :create, :update, :destroy ]

resources :recurring_occurrences, only: :index do
  member do
    post :mark_paid
    post :skip
    post :reopen
    patch :snooze
    patch :override_amount
  end

  resources :payments, only: :create, controller: "recurring_payments"
  resources :payment_candidates, only: :index, controller: "recurring_payment_candidates"
end

resources :recurring_payments, only: :destroy do
  member do
    post :confirm
    post :reject
  end
end

resources :recurring_suggestions, only: :index do
  member do
    post :confirm
    post :dismiss
  end
end

resources :categories, only: [ :update, :destroy ], controller: "category_changes" do
  post :merge, on: :collection
end

resources :tags, only: [] do
  resource :replacement, only: :create, controller: "tag_replacements"
end

resources :merchants, only: [ :index, :create, :update, :destroy ], controller: "merchant_changes" do
  post :merge, on: :collection
end

resource :transaction_categorization, path: "transactions/categorize", only: [ :show, :create ] do
  get :matches
  post :undo
end

resources :transactions, only: [] do
  post :mark_as_recurring, on: :member, to: "recurring_marks#create"
  resource :transfer_match, only: [ :show, :create, :destroy ]
  resource :pending_duplicate, only: [ :show, :create, :destroy ]
  resource :reporting, only: :update, controller: "transaction_reporting"
end

resources :valuations, only: :destroy, controller: "valuation_deletions"

resources :accounts, only: [] do
  resource :recalculation, only: [ :show, :create ]
  resources :valuations, only: :index, controller: "account_valuations" do
    post :preview, on: :collection
  end
  resources :trades, only: [ :index, :update ], controller: "account_trades"
end

resource :security_search, only: :show

resources :insights, only: [], controller: "insight_changes" do
  post :refresh, on: :collection
  patch :unacknowledge, on: :member
end

post "sync/presence", to: "sync_presences#create"

resources :family_exports, only: :destroy, controller: "family_export_changes" do
  post :cancel, on: :member
end

resources :account_statements, only: :destroy, controller: "account_statement_changes" do
  member do
    patch :link
    patch :unlink
    patch :reject
  end
end

resources :automatic_imports, only: [ :show, :create, :destroy ] do
  post :publish, on: :member
end

resource :current_user, path: "users/me", only: [ :show, :update ] do
  resource :picture, only: [ :show, :create, :destroy ], controller: "user_pictures"
  resource :email_change, only: :create do
    post :resend, on: :collection
  end
  resource :security, only: :show, controller: "user_security"
  resource :password, only: :update, controller: "user_passwords"
  resource :two_factor, only: [], controller: "user_two_factor" do
    post :setup
    post :confirm
    post :disable
  end
  resources :sso_identities, only: :destroy, controller: "user_sso_identities"
end

post "users/reset/sample_data", to: "sample_data_resets#create"

resources :family_members, only: [ :index, :destroy ]
resources :family_invitations, only: [ :index, :create, :destroy ]
resources :budget_shares, only: [ :index, :update ]
resource :family_settings, only: :update, controller: "family_setting_changes"
resource :setting_choices, only: :show
