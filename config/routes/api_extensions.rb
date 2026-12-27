# Drawn first inside the api/v1 namespace, so a literal path here wins over an
# `:id` route in config/routes.rb.
resources :budgets, only: :update do
  resources :moves, only: :create, controller: "budget_moves"
end
resources :budget_copies, only: [ :index, :create ]
resources :budget_categories, only: :update do
  resource :rollover, only: :update, controller: "budget_rollovers"
end
resource :transfer_review, only: [ :show, :create, :update ]
resources :transfers, only: :update do
  post :mark_as_recurring, on: :member, to: "recurring_transfer_marks#create"
end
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

resource :recurring_detection, only: [ :show, :update ] do
  post :identify
  post :cleanup
end

resources :recurring_suggestions, only: :index do
  member do
    post :confirm
    post :dismiss
  end
end

# Before the routes with an id, which would take "lock" and "all" for one.
resources :categories, only: [] do
  collection do
    resource :lock, only: [ :show, :update ], controller: "category_locks", as: :category_lock
    post :defaults, to: "category_sets#create"
    delete :all, to: "category_sets#destroy"
  end
end
resources :categories, only: [ :update, :destroy ], controller: "category_changes" do
  post :merge, on: :collection
end

resources :tags, only: [] do
  delete :all, on: :collection, to: "tag_sets#destroy"
  resource :replacement, only: :create, controller: "tag_replacements"
end

resource :merchant_enhancement, path: "merchants/enhancement", only: [ :show, :create ]
resources :merchants, only: [ :index, :create, :update, :destroy ], controller: "merchant_changes" do
  post :merge, on: :collection
  post :logo, on: :member, to: "merchant_logos#create"
  delete :logo, on: :member, to: "merchant_logos#destroy"
end

resources :merchant_suggestions, only: :index do
  post :merge, on: :collection
  post :reject, on: :collection
end
resource :merchant_matching, only: :update

resources :merchant_aliases, only: [ :index, :create, :update, :destroy ] do
  resource :existing_transactions, only: [ :show, :create, :destroy ], controller: "merchant_alias_transactions"
end

resource :transaction_categorization, path: "transactions/categorize", only: [ :show, :create ] do
  get :matches
  post :undo
end

resource :transaction_bulk_update, path: "transactions/bulk_update", only: :create
resources :transactions, only: [] do
  resource :details, only: [ :show, :update ], controller: "transaction_details" do
    post :unlock
  end
  post :mark_as_recurring, on: :member, to: "recurring_marks#create"
  resource :transfer_match, only: [ :show, :create, :destroy ]
  resource :pending_duplicate, only: [ :show, :create, :destroy ]
  resource :merchant_match, only: [ :show, :destroy ], controller: "transaction_merchant_matches"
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

resources :account_statements, only: [ :update, :destroy ], controller: "account_statement_changes" do
  member do
    get :download, to: "account_statement_details#download"
    get :reconciliation, to: "account_statement_details#reconciliation"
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
resources :settings_pages, only: :index

# The connection is given as ?provider_type=, as every provider has its own table
resources :provider_connections, only: [] do
  resource :sync, only: :create, controller: "provider_connection_syncs"
  resource :sync_schedule, only: :update, controller: "provider_connection_schedules"
end
post "syncs/:id/cancel", to: "sync_cancellations#create"

resources :ai_prompts, only: [ :index, :update ], param: :key
resources :classifier_rules, only: [ :index, :update ]
resource :ai_usage, only: :show

resources :instance_settings, only: [ :index, :show, :update ], param: :group
delete "instance_settings/:group/secrets/:key", to: "instance_settings#remove_secret"
post "instance_settings/:group/actions/:key", to: "instance_settings#run_action"
resources :invite_codes, only: [ :index, :create, :destroy ]

resource :rule_layout, only: [ :show, :update ]
resource :rule_options, only: :show, controller: "rule_options"

resources :rules, only: [ :create, :update, :destroy ], controller: "rule_changes" do
  delete :destroy_all, on: :collection
end

resources :rules, only: [], controller: "rule_applications" do
  collection do
    post :preview
    get :confirm_all
    post :apply_all
    post :clear_ai_cache
  end
  member do
    post :preview
    get :confirm
    post :apply
  end
end

resources :rule_groups, only: [ :create, :update, :destroy ] do
  member do
    patch :reorder
    patch :activation
  end
end

resources :import_setups, only: %i[index create]

resources :imports, only: :destroy, controller: "import_changes" do
  member do
    get :overview, to: "import_changes#overview"
    post :publish, to: "import_changes#publish"
    post :revert, to: "import_changes#revert"
    post :cancel, to: "import_changes#cancel"
  end

  resource :setup, only: [ :show, :update ], controller: "import_setups" do
    patch :file
    post :template
    resources :rows, only: [ :index, :update, :destroy ], controller: "import_setup_rows"
    resources :mappings, only: [ :index, :update ], controller: "import_setup_mappings"
  end
end
