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

resource :account_form, only: :show
resource :account_order, only: [ :show, :update ]
resources :accounts, only: [ :create, :update, :destroy ], controller: "account_changes", param: :account_id
resources :accounts, only: [] do
  resource :details, only: :show, controller: "account_details"
  resource :logo, only: [ :show, :create, :destroy ], controller: "account_logos" do
    get :candidates
  end
  resource :sharing, only: [ :show, :update ], controller: "account_sharings" do
    patch :finance_inclusion
  end
  %i[enable disable set_default remove_default unlink reconcile_all].each do |action|
    post action, to: "account_actions##{action}"
  end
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
