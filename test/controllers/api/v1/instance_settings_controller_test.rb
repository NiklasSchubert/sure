# frozen_string_literal: true

require "test_helper"

class Api::V1::InstanceSettingsControllerTest < ActionDispatch::IntegrationTest
  include SettingsApiTestHelper

  HOUSEHOLD_GROUPS = %w[assistant maintenance].freeze
  INSTANCE_GROUPS = %w[ai_provider logos market_data property_valuation sync].freeze
  SUPER_ADMIN_GROUPS = %w[sign_up demo_refresh].freeze

  setup { self_host }

  teardown { Setting.clear_cache }

  test "shows each admin the groups the web shows" do
    User.any_instance.stubs(:manages_instance_settings?).returns(false)
    assert_equal HOUSEHOLD_GROUPS, group_keys(@admin)

    act_as_manager
    assert_equal [ *HOUSEHOLD_GROUPS, *INSTANCE_GROUPS ].sort, group_keys(@admin).sort

    @admin.update!(role: "super_admin")
    assert_equal [ *HOUSEHOLD_GROUPS, *INSTANCE_GROUPS, *SUPER_ADMIN_GROUPS ].sort, group_keys(@admin).sort
  end

  test "describes a field the web shows for every field the web accepts" do
    act_as_manager
    @admin.update!(role: "super_admin", preferences: { "preview_features_enabled" => true })
    @family.update!(assistant_type: "external", categorization_provider: "jev")
    Setting.onboarding_state = "invite_only"
    Setting.securities_providers = "twelve_data,tiingo,eodhd,alpha_vantage,tinkoff_invest,mansa"

    keys = described_keys
    Setting.llm_provider = "anthropic"
    keys |= described_keys

    permitted = Settings::HostingsController.new.then do |controller|
      controller.params = ActionController::Parameters.new(setting: Setting.defined_fields.to_h { |field| [ field.key, "x" ] }.merge(securities_providers: [ "x" ]))
      controller.send(:hosting_params).keys
    end
    # The web's older single choice, which securities_providers replaced
    assert_equal permitted.sort - [ "securities_provider" ], keys.sort - InstanceSettings::HOUSEHOLD_SETTINGS
    assert_equal InstanceSettings::HOUSEHOLD_SETTINGS.sort, keys.sort & InstanceSettings::HOUSEHOLD_SETTINGS
  end

  test "finds only the groups of the list" do
    User.any_instance.stubs(:manages_instance_settings?).returns(false)

    %w[sync sign_up categorization missing].each do |group|
      get "/api/v1/instance_settings/#{group}", headers: app_headers(@admin)
      assert_api_error :not_found, "record_not_found"
    end
  end

  test "only the assistant's group asks the gateway, and once" do
    act_as_manager
    use_external_assistant
    Assistant::External::ModelCatalog.any_instance.expects(:models).never
    group_keys(@admin)
    fields_for(@admin, "sync")

    Assistant::External::ModelCatalog.any_instance.expects(:models).once.returns([ { id: "agent", label: "Agent" } ])
    change @admin, "assistant", "assistant_type", "external"
    assert_response :success
    assert_equal [ "agent" ], response.parsed_body["group"]["fields"].last["choices"].pluck("value")
  end

  test "an unreadable assistant URL stays out of the answer" do
    act_as_manager
    use_external_assistant url: "https://user:hunter 2@agent.example.com/v1/chat/completions" # pipelock:ignore Credential in URL

    hint = fields_for(@admin, "assistant")["external_assistant_model"]["hint"]
    assert_includes hint, "not a valid URL"
    assert_not_includes response.body, "hunter 2"

    change @admin, "assistant", "external_assistant_token", "new"
    change @admin, "assistant", "external_assistant_url", "https://user:hunter 3@agent.example.com" # pipelock:ignore Credential in URL
    assert_not_includes response.body, "hunter"
  end

  test "says that parts of a URL are hidden" do
    act_as_manager
    Setting.openai_model = "local"
    hint_of = -> { fields_for(@admin, "ai_provider")["openai_uri_base"]["hint"] }
    warning = I18n.t("settings.hostings.hidden_url_parts")

    Setting.openai_uri_base = "https://LLM.example.com/v1"
    assert_not_includes hint_of.call, warning
    Setting.openai_uri_base = "https://user:hunter2@llm.example.com/v1" # pipelock:ignore Credential in URL
    assert_includes hint_of.call, warning
  end

  test "never stores the mask of a secret" do
    act_as_manager
    Setting.brand_fetch_client_id = "client"
    Setting.twelve_data_api_key = "key"
    Setting.exchange_rate_provider = "twelve_data"

    change @admin, "logos", "brand_fetch_client_id", "********"
    assert_response :success
    change @admin, "market_data", "twelve_data_api_key", "********"
    assert_response :success

    assert_equal %w[client key], [ Setting.brand_fetch_client_id, Setting.twelve_data_api_key ]
  end

  test "says in German that an endpoint needs a model" do
    act_as_manager

    patch "/api/v1/instance_settings/ai_provider?locale=de", params: { setting: { openai_uri_base: "https://llm.example.com/v1" } },
          headers: app_headers(@admin), as: :json

    assert_equal I18n.t("settings.hostings.update.openai_model_required_for_uri_base", locale: :de), response.parsed_body["message"]
    assert_includes response.parsed_body["message"], "Basis-URL"
  end

  test "says only whether a secret is set" do
    act_as_manager
    Setting.openai_access_token = "sk-very-secret"
    Setting.openai_uri_base = "https://user:hunter2@llm.example.com/v1?key=hunter2"

    fields = fields_for(@admin, "ai_provider")

    assert_equal [ "secret", nil, true ], fields["openai_access_token"].values_at("kind", "value", "present")
    assert_not_includes response.body, "sk-very-secret"
    assert_not_includes response.body, "hunter2"
    assert_includes fields["openai_uri_base"]["value"], "llm.example.com"
  end

  test "saves each kind of value" do
    act_as_manager

    {
      [ "sync", "syncs_include_pending" ] => false,
      [ "sync", "page_cache_days" ] => 9,
      [ "ai_provider", "openai_json_mode" ] => "strict",
      [ "ai_provider", "llm_context_window" ] => 4096,
      [ "market_data", "exchange_rate_provider" ] => "yahoo_finance",
      [ "market_data", "securities_providers" ] => %w[yahoo_finance mfapi]
    }.each do |(group, key), value|
      change @admin, group, key, value
      assert_response :success, key
      field = response.parsed_body["group"]["fields"].find { |candidate| candidate["key"] == key }
      assert_equal value, field["value"], key
    end

    assert_equal [ false, 9, "strict", 4096, "yahoo_finance", %w[yahoo_finance mfapi] ], [
      Setting.syncs_include_pending, Setting.page_cache_days, Setting.openai_json_mode, Setting.llm_context_window,
      Setting.exchange_rate_provider, Setting.enabled_securities_providers
    ]
  end

  test "an empty secret changes nothing, removing it is a step of its own" do
    act_as_manager
    Setting.twelve_data_api_key = "old"
    Setting.exchange_rate_provider = "twelve_data"

    change @admin, "market_data", "twelve_data_api_key", ""
    assert_response :success
    assert_equal "old", Setting.twelve_data_api_key

    change @admin, "market_data", "twelve_data_api_key", "new"
    assert_response :success
    assert_equal "new", Setting.twelve_data_api_key
    assert_not_includes response.body, "new\""

    delete "/api/v1/instance_settings/market_data/secrets/twelve_data_api_key", headers: app_headers(@admin), as: :json
    assert_response :success
    assert_nil Setting.twelve_data_api_key

    delete "/api/v1/instance_settings/market_data/secrets/exchange_rate_provider", headers: app_headers(@admin), as: :json
    assert_api_error :not_found, "record_not_found"
  end

  test "sending a shown URL back keeps the credentials in it" do
    act_as_manager
    stored = "https://user:hunter2@llm.example.com/v1"
    Setting.openai_uri_base = stored
    Setting.openai_model = "local"

    change @admin, "ai_provider", "openai_uri_base", fields_for(@admin, "ai_provider")["openai_uri_base"]["value"]

    assert_response :success
    assert_equal stored, Setting.openai_uri_base
  end

  test "checks an endpoint together with its model" do
    act_as_manager

    change @admin, "ai_provider", "openai_uri_base", "https://llm.example.com/v1"
    assert_api_error :unprocessable_entity, "validation_failed"
    assert_nil Setting.openai_uri_base.presence

    change @admin, "ai_provider", "openai_model", "local"
    change @admin, "ai_provider", "openai_uri_base", "https://llm.example.com/v1"
    assert_response :success
    assert_equal "https://llm.example.com/v1", Setting.openai_uri_base

    change @admin, "ai_provider", "openai_model", ""
    assert_api_error :unprocessable_entity, "validation_failed"
    assert_equal "local", Setting.openai_model
  end

  test "refuses what the web refuses" do
    act_as_manager

    {
      [ "ai_provider", "llm_context_window" ] => 1,
      [ "ai_provider", "llm_provider" ] => "other",
      [ "sync", "page_cache_days" ] => 0,
      [ "sync", "auto_sync_time" ] => "25:00",
      [ "sync", "auto_sync_enabled" ] => "1",
      [ "market_data", "securities_providers" ] => %w[yahoo_finance other],
      [ "assistant", "assistant_type" ] => "other",
      [ "maintenance", "missing" ] => 1
    }.each do |(group, key), value|
      before = Setting.auto_sync_time
      change @admin, group, key, value
      assert_includes [ 404, 422 ], response.status, key
      assert_equal before, Setting.auto_sync_time
    end

    [ {}, { setting: {} }, { setting: "x" }, { setting: { page_cache_days: 1, page_cache_max_mb: 1 } } ].each do |body|
      patch "/api/v1/instance_settings/sync", params: body, headers: app_headers(@admin), as: :json
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "does not change what an environment variable fixes" do
    act_as_manager
    with_env_overrides("TIINGO_API_KEY" => "from-env", "LLM_PROVIDER" => "openai") do
      field = fields_for(@admin, "ai_provider")["llm_provider"]
      assert_equal [ true, "openai" ], field.values_at("fixed", "value")

      change @admin, "ai_provider", "llm_provider", "anthropic"
      assert_api_error :unprocessable_entity, "validation_failed"
    end
    assert_equal "openai", Setting.llm_provider
    assert_equal false, fields_for(@admin, "ai_provider")["llm_provider"]["fixed"]
  end

  test "an admin who does not manage the instance changes only the household" do
    User.any_instance.stubs(:manages_instance_settings?).returns(false)

    change @admin, "assistant", "assistant_type", "external"
    assert_response :success
    assert_equal "external", @family.reload.assistant_type
    assert_equal [ "assistant_type" ], response.parsed_body["group"]["fields"].pluck("key")

    change @admin, "assistant", "external_assistant_url", "https://agent.example.com"
    assert_api_error :not_found, "record_not_found"
    change @admin, "sync", "page_cache_days", 9
    assert_api_error :not_found, "record_not_found"
    change @admin, "sign_up", "onboarding_state", "closed"
    assert_api_error :not_found, "record_not_found"
    run_action @admin, "disconnect_external_assistant", group: "assistant"
    assert_api_error :not_found, "record_not_found"
    assert_equal "external", @family.reload.assistant_type
  end

  test "only a super admin changes the sign-up" do
    act_as_manager
    change @admin, "sign_up", "onboarding_state", "closed"
    assert_api_error :not_found, "record_not_found"

    change @super_admin, "sign_up", "onboarding_state", "invite_only"
    assert_response :success
    assert_equal "invite_only", Setting.onboarding_state
    assert_includes response.parsed_body["group"]["fields"].pluck("key"), "invite_only_default_family_id"
  end

  test "categorisation needs the preview features" do
    assert_not_includes group_keys(@admin), "categorization"

    @admin.update!(preferences: { "preview_features_enabled" => true })
    change @admin, "categorization", "categorization_shadow_rate", 0.25
    assert_response :success
    assert_equal 0.25, @family.reload.categorization_shadow_rate.to_f

    [ "", 1.5, "abc" ].each do |rate|
      change @admin, "categorization", "categorization_shadow_rate", rate
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "runs the actions the web offers" do
    assert_enqueued_with(job: DataCacheClearJob, args: [ @family ]) { run_action @admin, "clear_cache" }
    assert_response :success
    assert response.parsed_body["notice"].present?

    MarketDataResetJob.expects(:enqueue_once).once.returns(:queued)
    run_action @admin, "reset_market_data"
    assert_api_error :not_found, "record_not_found"
    run_action @super_admin, "reset_market_data"
    assert_response :success

    MarketDataResetJob.stubs(:enqueue_once).returns(:failed)
    run_action @super_admin, "reset_market_data"
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "disconnects the external assistant" do
    act_as_manager
    @family.update!(assistant_type: "external")
    Setting.external_assistant_url = "https://agent.example.com"
    Setting.external_assistant_token = "token"
    Setting.external_assistant_model = "agent"
    Assistant::External::ModelCatalog.any_instance.stubs(:models).returns([ { id: "agent", label: "Agent" } ])

    run_action @admin, "disconnect_external_assistant", group: "assistant"

    assert_response :success
    assert_equal [ nil, nil, "builtin" ], [ Setting.external_assistant_url, Setting.external_assistant_token, @family.reload.assistant_type ]
  end

  test "an unreachable gateway still leaves the form usable" do
    act_as_manager
    @family.update!(assistant_type: "external")
    Setting.external_assistant_url = "https://agent.example.com"
    Setting.external_assistant_token = "token"
    Assistant::External::ModelCatalog.any_instance.stubs(:models).raises(Assistant::External::ModelCatalog::Error, "timeout")

    fields = fields_for(@admin, "assistant")

    assert_equal [ [], true ], [ fields["external_assistant_model"]["choices"], fields["external_assistant_model"]["hint"].include?("timeout") ]
  end

  test "is closed to members, guests, API keys and managed servers" do
    act_as_manager

    [ @member, @guest ].each { |user| assert_refused app_headers(user), "forbidden" }
    [ key_headers(@admin), other_client_headers(@admin) ].each do |headers|
      assert_changes_refused headers, "app_sign_in_required"
    end
    get "/api/v1/instance_settings", headers: app_headers(@admin, scopes: "read")
    assert_response :success
    patch "/api/v1/instance_settings/sync", params: { setting: { page_cache_days: 9 } }, headers: app_headers(@admin, scopes: "read"), as: :json
    assert_response :forbidden

    Rails.configuration.stubs(:app_mode).returns("managed".inquiry)
    [ @admin, @super_admin ].each { |user| assert_refused app_headers(user), "feature_disabled" }
    assert_nil Setting.page_cache_days
  end

  private

    def act_as_manager
      User.any_instance.stubs(:manages_instance_settings?).returns(true)
    end

    def use_external_assistant(url: "https://agent.example.com/v1/chat/completions")
      @family.update!(assistant_type: "external")
      Setting.external_assistant_url = url
      Setting.external_assistant_token = "token"
    end

    def group_keys(user)
      get "/api/v1/instance_settings", headers: app_headers(user)
      assert_response :success
      response.parsed_body["groups"].each { |group| assert group["title"].present? }.pluck("key")
    end

    def fields_for(user, group)
      get "/api/v1/instance_settings/#{group}", headers: app_headers(user)
      assert_response :success
      response.parsed_body["fields"].index_by { |field| field["key"] }
    end

    def described_keys
      group_keys(@admin).flat_map { |group| fields_for(@admin, group).keys }
    end

    def change(user, group, key, value)
      patch "/api/v1/instance_settings/#{group}", params: { setting: { key => value } }, headers: app_headers(user), as: :json
    end

    def run_action(user, key, group: "maintenance")
      post "/api/v1/instance_settings/#{group}/actions/#{key}", headers: app_headers(user), as: :json
    end

    def assert_refused(headers, error)
      get "/api/v1/instance_settings", headers: headers
      assert_api_error :forbidden, error
      get "/api/v1/instance_settings/sync", headers: headers
      assert_api_error :forbidden, error
      assert_changes_refused headers, error
    end

    def assert_changes_refused(headers, error)
      patch "/api/v1/instance_settings/sync", params: { setting: { page_cache_days: 9 } }, headers: headers, as: :json
      assert_api_error :forbidden, error
      delete "/api/v1/instance_settings/market_data/secrets/twelve_data_api_key", headers: headers, as: :json
      assert_api_error :forbidden, error
      assert_no_enqueued_jobs(only: DataCacheClearJob) do
        post "/api/v1/instance_settings/maintenance/actions/clear_cache", headers: headers, as: :json
      end
      assert_api_error :forbidden, error
    end
end
