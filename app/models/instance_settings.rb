# The self-hosting settings a user may change, grouped and worded as on the web
# page, for clients that build their forms from it. Values set by environment
# variables are fixed. Secrets are never part of it, only whether there is one.
class InstanceSettings
  Choice = Data.define(:value, :label, :hint)
  Group = Data.define(:key, :title, :note, :fields, :actions)
  Action = Data.define(:key, :label, :hint, :confirm_title, :confirm_body, :destructive)
  # `value` is what #save takes for the kind: true or false for a switch, a
  # list for choices, text or a number for the rest, and always nil for a secret.
  Field = Data.define(:key, :kind, :label, :hint, :value, :placeholder, :choices, :minimum, :maximum, :fixed, :present) do
    def initialize(hint: nil, value: nil, placeholder: nil, choices: [], minimum: nil, maximum: nil, fixed: false, present: nil, **rest)
      super(hint:, value:, placeholder:, choices:, minimum:, maximum:, fixed:, present: present.nil? ? value.present? : present, **rest)
    end
  end

  GROUP_TITLES = {
    "assistant" => "show.ai_assistant",
    "ai_provider" => "llm_provider_selector.title",
    "categorization" => "categorization_provider_selector.title",
    "logos" => "brand_fetch_settings.title",
    "market_data" => "show.financial_data_providers",
    "property_valuation" => "show.property_valuation_providers",
    "sync" => "show.sync_settings",
    "sign_up" => "show.invites",
    "demo_refresh" => "show.demo_refresh",
    "maintenance" => "show.danger_zone"
  }.freeze
  private_constant :GROUP_TITLES

  GROUPS = GROUP_TITLES.keys.freeze

  # Stored on the household, so any of its admins may change them
  HOUSEHOLD_SETTINGS = %w[
    assistant_type categorization_provider categorization_confidence_threshold categorization_shadow_rate
  ].freeze

  ENDPOINT_AND_MODEL_PAIRS = [ %w[openai_uri_base openai_model], %w[anthropic_base_url anthropic_model] ].freeze
  private_constant :ENDPOINT_AND_MODEL_PAIRS

  # A cache clear can only reload rates and prices when a provider is configured
  def self.market_data_provider_configured?
    ExchangeRate.configured_provider.present? || Security.provider.present?
  end

  # Households of the demo account, whose data may be replaced
  def self.demo_families
    demo_email = Rails.application.config_for(:demo).with_indifferent_access.fetch(:email)
    Family.joins(:users)
          .where(users: { email: demo_email, role: :admin })
          .where.not(id: User.super_admin.select(:family_id))
          .distinct
  end

  def initialize(user)
    @user = user
    @family = user.family
  end

  # Without their fields, as those of the assistant ask its gateway.
  # @return [Hash{String => String}] titles by key, of the groups the user may change
  def group_titles
    GROUP_TITLES.select { |key, _| may_change?(key) }.transform_values { |title| text(title) }
  end

  # @return [Group, nil] nil also when the user may not change anything in it
  def find_group(key)
    send(:"#{key}_group") if may_change?(key)
  end

  # @param entered [Object] of the type of the field's value. "" clears it, but
  #   leaves a secret as it is, see #remove
  # @return [String, nil] what the user should know although it was saved
  # @raise [Setting::ValidationError]
  def save(field, entered)
    form_value = to_form_value(field, entered)
    is_untouched_secret = field.kind == "secret" && form_value.empty?
    # A URL is shown without its credentials, and saving that would drop them
    is_shown_url = field.kind == "url" && form_value == field.value.to_s
    return if is_untouched_secret || is_shown_url

    apply(field, form_value)
  end

  # @return [String, nil] what the user should know although it was removed
  # @raise [Setting::ValidationError]
  def remove(secret)
    apply(secret, "")
  end

  # @return [String] what has been started or done
  # @raise [Setting::ValidationError]
  def run(action)
    case action.key
    when "clear_cache"
      DataCacheClearJob.perform_later(family)
      text("clear_cache.cache_cleared")
    when "reset_market_data"
      reset_market_data
    when "disconnect_external_assistant"
      Update.disconnect_external_assistant!(family)
      text("disconnect_external_assistant.external_assistant_disconnected")
    end
  end

  private
    attr_reader :user, :family

    def may_change?(group_key)
      return false unless group_key.in?(GROUPS) && user.admin?

      case group_key
      when "assistant", "maintenance" then true
      when "categorization" then user.preview_features_enabled?
      when "sign_up", "demo_refresh" then user.super_admin?
      else manages_instance?
      end
    end

    def build_group(key, fields:, note: nil, actions: [])
      Group.new(key:, title: text(GROUP_TITLES.fetch(key)), note:, fields:, actions:)
    end

    def apply(field, form_value)
      changes = { field.key => form_value }
      is_household_setting = field.key.in?(HOUSEHOLD_SETTINGS)
      scoped_changes = is_household_setting ? { family_params: changes } : { setting: changes.merge(checked_together_with(field.key)) }
      update = Update.new(user: user, **scoped_changes.transform_values(&:with_indifferent_access))
      update.save!

      return text("update.scheduler_sync_failed") if update.scheduler_failed?
      text("assistant_settings.external_agent_reselect") if update.agent_reselect_required?
    end

    # The web submits these pairs in one form, and Update checks them as a pair
    def checked_together_with(key)
      partner = ENDPOINT_AND_MODEL_PAIRS.find { |pair| pair.include?(key) }.to_a.without(key).first
      return {} if partner.nil? || fixed?(partner.upcase)

      { partner => Setting.public_send(partner).to_s }
    end

    def manages_instance?
      return @manages_instance if defined?(@manages_instance)

      @manages_instance = user.manages_instance_settings?
    end

    def text(key, **options)
      I18n.t("settings.hostings.#{key}", **options)
    end

    def assistant_group
      type = family.effective_assistant_type
      is_external = type == "external"
      manages_connection = is_external && manages_instance?
      build_group(
        "assistant",
        note: assistant_note(type),
        fields: [ assistant_type_field(type), *(external_assistant_fields if manages_connection) ],
        actions: [ *(disconnect_action if manages_connection && disconnectable?) ]
      )
    end

    def assistant_note(type)
      notes = []
      notes << text("show.instance_settings_restricted") unless manages_instance?
      notes << text("assistant_settings.mcp_only_help") if type == "mcp_only"
      notes.concat(text("assistant_settings.external_info.items")) if type == "external"
      notes.join("\n\n").presence
    end

    def assistant_type_field(type)
      choice("assistant_type", "assistant_settings.type_label",
             hint: text("assistant_settings.description"), env: "ASSISTANT_TYPE", value: type,
             choices: Family::ASSISTANT_TYPES.map { |value| [ value, text("assistant_settings.type_#{value}") ] })
    end

    def external_assistant_fields
      config = Assistant::External.config
      agents, problem = external_agents(config)
      [
        url("external_assistant_url", "assistant_settings.url_label",
            hint: text("assistant_settings.url_help"), placeholder: text("assistant_settings.url_placeholder"), value: config.url),
        secret("external_assistant_token", text("assistant_settings.token_label"), hint: text("assistant_settings.token_help")),
        choice("external_assistant_model", "assistant_settings.agent_id_label",
               hint: problem || text("assistant_settings.agent_id_help"), value: config.model,
               choices: agents.map { |agent| [ agent[:id], agent[:label] ] })
      ]
    end

    def external_agents(config)
      return [ [], text("assistant_settings.agent_discovery_configure_first") ] if config.url.blank? || config.token.blank?

      @external_agents ||= {}
      @external_agents[[ config.url, config.token ]] ||= discover_agents(config)
    end

    def discover_agents(config)
      # Asked while the client waits, so a stalled gateway must not hold it up
      catalog = Assistant::External::ModelCatalog.new(url: config.url, token: config.token, open_timeout: 3, read_timeout: 5)
      [ catalog.models, nil ]
    rescue Assistant::External::ModelCatalog::Error => error
      [ [], text("assistant_settings.agent_discovery_error", error: error.message) ]
    end

    def disconnectable?
      Assistant::External.configured? && !fixed?("EXTERNAL_ASSISTANT_URL")
    end

    def disconnect_action
      Action.new(
        key: "disconnect_external_assistant",
        label: text("assistant_settings.disconnect_button"),
        hint: text("assistant_settings.disconnect_description"),
        confirm_title: text("assistant_settings.confirm_disconnect.title"),
        confirm_body: text("assistant_settings.confirm_disconnect.body"),
        destructive: true
      )
    end

    def ai_provider_group
      provider = Setting.llm_provider.to_s.downcase == "anthropic" ? "anthropic" : "openai"
      build_group(
        "ai_provider",
        note: text("llm_provider_selector.data_retention"),
        fields: [
          choice("llm_provider", "llm_provider_selector.provider_label",
                 hint: text("llm_provider_selector.provider_help"), value: provider,
                 choices: %w[openai anthropic].map { |value| [ value, text("llm_provider_selector.provider_#{value}") ] }),
          llm_number("llm_max_items_per_call", "llm_provider_selector.max_items_per_call", placeholder: 25),
          *(provider == "anthropic" ? anthropic_fields : openai_fields)
        ]
      )
    end

    def anthropic_fields
      [
        secret("anthropic_access_token", text("anthropic_settings.access_token_label"),
               env: %w[ANTHROPIC_ACCESS_TOKEN ANTHROPIC_API_KEY]),
        url("anthropic_base_url", "anthropic_settings.base_url_label", placeholder: text("anthropic_settings.base_url_placeholder")),
        text_field("anthropic_model", "anthropic_settings.model_label",
                   hint: text("anthropic_settings.model_help"), placeholder: text("anthropic_settings.model_placeholder"))
      ]
    end

    def openai_fields
      json_modes = { "" => "auto", "strict" => "strict", "none" => "none", "json_object" => "json_object" }
      [
        secret("openai_access_token", text("openai_settings.access_token_label")),
        url("openai_uri_base", "openai_settings.uri_base_label",
            hint: text("openai_settings.uri_base_local_help"), placeholder: text("openai_settings.uri_base_placeholder")),
        text_field("openai_model", "openai_settings.model_label",
                   hint: "#{text("openai_settings.model_required_help")} #{text("openai_settings.model_function_calling_help")}",
                   placeholder: text("openai_settings.model_placeholder")),
        choice("openai_json_mode", "openai_settings.json_mode_label",
               hint: text("openai_settings.json_mode_help"), env: "LLM_JSON_MODE",
               choices: json_modes.map { |value, name| [ value, text("openai_settings.json_mode_#{name}") ] }),
        llm_number("llm_context_window", "openai_settings.context_window", placeholder: 2048),
        llm_number("llm_max_response_tokens", "openai_settings.max_response_tokens", placeholder: 512),
        llm_number("openai_request_timeout", "openai_settings.openai_request_timeout", placeholder: Provider::Openai::DEFAULT_REQUEST_TIMEOUT),
        llm_number("ai_response_timeout", "openai_settings.ai_response_timeout", placeholder: Chat::DEFAULT_RESPONSE_TIMEOUT.to_i),
        llm_number("ai_health_probe_timeout", "openai_settings.ai_health_probe_timeout", placeholder: AiHealth::Probe::DEFAULT_TIMEOUT,
                   # Probe.timeout ignores a non-positive value from the environment
                   fixed: ENV["AI_HEALTH_PROBE_TIMEOUT"].to_s.strip.to_i.positive?)
      ]
    end

    def categorization_group
      provider = family.effective_categorization_provider
      uses_jev = provider == "jev"
      build_group(
        "categorization",
        note: (jev_note if uses_jev),
        fields: [
          choice("categorization_provider", "categorization_provider_selector.provider_label",
                 hint: text("categorization_provider_selector.provider_help"), value: provider,
                 choices: Family::CATEGORIZATION_PROVIDERS.map { |value| [ value, text("categorization_provider_selector.provider_#{value}") ] }),
          *(jev_fields if uses_jev && manages_instance?),
          *(rate("categorization_confidence_threshold", "confidence_threshold") if uses_jev),
          rate("categorization_shadow_rate", "shadow_rate")
        ]
      )
    end

    # Names the host the transactions go to, which can be a gateway in front of Jev
    def jev_note
      key = "categorization_provider_selector"
      sharing = Provider::Jev.effective_proxied? ? text("#{key}.data_retention_proxied", host: Provider::Jev.effective_host) : text("#{key}.data_retention_direct")
      Provider::Jev.configured? ? sharing : "#{text("#{key}.jev_not_configured")}\n\n#{sharing}"
    end

    def jev_fields
      [
        secret("jev_api_key", text("jev_settings.api_key_label")),
        url("jev_endpoint", "jev_settings.endpoint_label",
            placeholder: text("jev_settings.endpoint_placeholder"), value: Provider::Jev.effective_endpoint),
        text_field("jev_model", "jev_settings.model_label",
                   hint: text("jev_settings.model_help"), placeholder: text("jev_settings.model_placeholder"), value: Provider::Jev.effective_model)
      ]
    end

    def rate(key, name)
      build(key, "decimal", text("categorization_provider_selector.#{name}_label"),
            hint: text("categorization_provider_selector.#{name}_help"),
            value: family.public_send(:"effective_#{key}"), minimum: 0, maximum: 1)
    end

    def logos_group
      build_group(
        "logos",
        fields: [
          secret("brand_fetch_client_id", text("brand_fetch_settings.label"), hint: text("brand_fetch_settings.description")),
          switch("brand_fetch_high_res_logos", "brand_fetch_settings.high_res_label",
                 hint: text("brand_fetch_settings.high_res_description")),
          switch("merchant_logo_fetch_enabled", "merchant_logo_settings.label",
                 hint: text("merchant_logo_settings.description"), value: Setting.fetches_merchant_logos?)
        ]
      )
    end

    SECURITIES_PROVIDER_HINTS = {
      "twelve_data" => "twelve_data_hint", "yahoo_finance" => "yahoo_finance_hint", "tiingo" => "requires_api_key",
      "eodhd" => "requires_api_key_eodhd", "alpha_vantage" => "requires_api_key_alpha_vantage", "mfapi" => "mfapi_hint",
      "binance_public" => "binance_public_hint", "moex_public" => "moex_public_hint",
      "tinkoff_invest" => "tinkoff_invest_hint", "mansa" => "requires_api_key_mansa"
    }.freeze
    private_constant :SECURITIES_PROVIDER_HINTS

    def market_data_group
      rate_provider = ENV["EXCHANGE_RATE_PROVIDER"].presence || Setting.exchange_rate_provider
      price_providers = Setting.enabled_securities_providers
      build_group(
        "market_data",
        fields: [
          choice("exchange_rate_provider", "provider_selection.exchange_rate_provider_label",
                 hint: text("provider_selection.exchange_rate_description"), value: rate_provider,
                 choices: %w[twelve_data yahoo_finance moex_public frankfurter].map { |value| [ value, text("provider_selection.providers.#{value}") ] }),
          build("securities_providers", "choices", text("provider_selection.securities_title"),
                hint: text("provider_selection.securities_description"), env: %w[SECURITIES_PROVIDERS SECURITIES_PROVIDER],
                value: price_providers,
                choices: choices(SECURITIES_PROVIDER_HINTS.map { |value, hint| [ value, text("provider_selection.providers.#{value}"), text("provider_selection.#{hint}") ] })),
          *market_data_keys(rate_provider, price_providers).map { |provider| provider_key(provider) }
        ]
      )
    end

    def market_data_keys(rate_provider, price_providers)
      keys = %w[twelve_data tiingo eodhd alpha_vantage tinkoff_invest mansa] & [ rate_provider, *price_providers ]
      # Its token also loads brand logos
      has_tinkoff_token = ENV["TINKOFF_INVEST_API_KEY"].present? || Setting.tinkoff_invest_api_key.present?
      return keys unless has_tinkoff_token || price_providers.include?("moex_public")

      keys | %w[tinkoff_invest]
    end

    def property_valuation_group
      build_group(
        "property_valuation",
        fields: %w[rentcast realie chimnie terrascoutx].map { |provider| provider_key(provider) }
      )
    end

    def provider_key(provider)
      scope = "#{provider}_settings"
      secret("#{provider}_api_key", "#{text("#{scope}.title")}: #{text("#{scope}.label")}", hint: text("#{scope}.description"))
    end

    def sync_group
      build_group(
        "sync",
        fields: [
          switch("syncs_include_pending", "sync_settings.include_pending_label",
                 hint: text("sync_settings.include_pending_description"), env: %w[SIMPLEFIN_INCLUDE_PENDING PLAID_INCLUDE_PENDING]),
          switch("auto_sync_enabled", "sync_settings.auto_sync_label", hint: text("sync_settings.auto_sync_description"), env: nil),
          *(time("auto_sync_time") if Setting.auto_sync_enabled),
          switch("market_data_sync_enabled", "sync_settings.market_data_sync_label", hint: text("sync_settings.market_data_sync_description"), env: nil),
          *(time("market_data_sync_time") if Setting.market_data_sync_enabled),
          *Setting::PAGE_CACHE_SETTINGS.map { |key, (range, default)| page_cache_field(key, range, default) }
        ]
      )
    end

    def time(key)
      build(key, "time", text("sync_settings.#{key}_label"),
            hint: text("sync_settings.#{key}_description"), env: nil, value: Setting.public_send(key))
    end

    def page_cache_field(key, range, default)
      sizes = ActiveSupport::NumberHelper
      from_env = Setting.page_cache_env_value(key)
      build(key.to_s, "number", text("sync_settings.#{key}_label"),
            hint: text("sync_settings.#{key}_description",
                       default_days: default, default_minutes: default, default_mb: default,
                       used: sizes.number_to_human_size(PageCache.total_bytes), limit: sizes.number_to_human_size(PageCache.max_bytes)),
            value: from_env || Setting.public_send(key), fixed: from_env.present?,
            placeholder: default.to_s, minimum: range.min, maximum: range.max)
    end

    def sign_up_group
      build_group(
        "sign_up",
        fields: [
          choice("onboarding_state", "invite_code_settings.title",
                 hint: text("invite_code_settings.description", product: Rails.configuration.x.product_name), env: nil,
                 choices: Setting::ONBOARDING_STATES.map { |value| [ value, text("invite_code_settings.states.#{value}") ] }),
          switch("require_email_confirmation", "invite_code_settings.email_confirmation_title",
                 hint: text("invite_code_settings.email_confirmation_description"), env: nil),
          *(default_family_field if Setting.onboarding_state == "invite_only")
        ]
      )
    end

    def default_family_field
      choice("invite_only_default_family_id", "invite_code_settings.default_family_title",
             hint: text("invite_code_settings.default_family_description"), env: nil,
             choices: [ [ "", text("invite_code_settings.default_family_none") ], *Family.pluck(:id, :name) ])
    end

    def demo_refresh_group
      build_group(
        "demo_refresh",
        note: text("demo_refresh_settings.description"),
        fields: [
          choice("demo_family_refresh_family_id", "demo_refresh_settings.family_label", env: nil,
                 choices: [ [ "", text("demo_refresh_settings.none") ], *self.class.demo_families.map { |family| [ family.id, "#{family.name} (##{family.id})" ] } ]),
          switch("demo_family_refresh_enabled", "demo_refresh_settings.enabled_label", env: nil)
        ]
      )
    end

    def maintenance_group
      build_group(
        "maintenance",
        fields: [],
        actions: [ clear_cache_action, *(reset_market_data_action if user.super_admin?) ]
      )
    end

    def clear_cache_action
      suffix = "_without_provider" unless self.class.market_data_provider_configured?
      Action.new(
        key: "clear_cache",
        label: text("show.clear_cache"),
        hint: text("show.clear_cache_warning#{suffix}"),
        confirm_title: text("show.confirm_clear_cache.title"),
        confirm_body: text("show.confirm_clear_cache.body#{suffix}"),
        destructive: false
      )
    end

    def reset_market_data_action
      Action.new(
        key: "reset_market_data",
        label: text("show.reset_market_data"),
        hint: text("show.reset_market_data_warning"),
        confirm_title: text("show.confirm_reset_market_data.title"),
        confirm_body: text("show.confirm_reset_market_data.body"),
        destructive: true
      )
    end

    def reset_market_data
      case MarketDataResetJob.enqueue_once
      when :queued then text("reset_market_data.market_data_reset")
      when :already_queued then text("reset_market_data.market_data_reset_already_queued")
      else raise Setting::ValidationError, text("reset_market_data.market_data_reset_failed")
      end
    end

    # The variables that fix a setting carry its name unless `env` says otherwise.
    def build(key, kind, label, env: key.upcase, fixed: fixed?(env), **details)
      Field.new(key:, kind:, label:, fixed:, **details)
    end

    def fixed?(env)
      Array(env).any? { |name| ENV[name].present? }
    end

    # What is in force, as the environment wins over what is stored
    def current(key, env)
      Array(env).filter_map { |name| ENV[name].presence }.first || Setting.public_send(key)
    end

    def text_field(key, label, value: current(key, key.upcase), **details)
      build(key, "text", text(label), value:, **details)
    end

    # Its credentials are cut out: a gateway URL can carry them
    def url(key, label, value: current(key, key.upcase), hint: nil, **details)
      shown = value.present? ? Provider::Jev.redacted_endpoint(value) : value
      has_hidden_parts = value.present? && !shown.casecmp?(value)
      warning = I18n.t("settings.hostings.hidden_url_parts") if has_hidden_parts && !fixed?(key.upcase)
      build(key, "url", text(label), value: shown, hint: [ hint, warning ].compact.join("\n").presence, **details)
    end

    def secret(key, label, env: key.upcase, **details)
      build(key, "secret", label, env:, present: fixed?(env) || Setting.public_send(key).present?, **details)
    end

    def llm_number(key, text_key, placeholder:, fixed: fixed?(key.upcase))
      value = fixed ? ENV[key.upcase].to_i : Setting.public_send(key)
      build(key, "number", text("#{text_key}_label"), fixed:,
            hint: text("#{text_key}_help"), value:, placeholder: placeholder.to_s, minimum: Update::LLM_NUMERIC_MINIMUMS.fetch(key.to_sym))
    end

    def switch(key, label, env: key.upcase, **details)
      build(key, "switch", text(label), env:, value: Setting.public_send(key) == true, **details)
    end

    def choice(key, label, choices:, env: key.upcase, value: current(key, env), **details)
      build(key, "choice", text(label), env:, value: value.to_s, choices: choices(choices), **details)
    end

    def choices(rows)
      rows.map { |value, label, hint| Choice.new(value:, label:, hint:) }
    end

    # The web's form fields, which Update reads: a switch is "1" or "0"
    def to_form_value(field, entered)
      values = field.choices.map(&:value)
      converted =
        case field.kind
        when "switch" then { true => "1", false => "0" }[entered]
        when "choice" then entered if values.include?(entered)
        when "choices" then entered if entered.is_a?(Array) && (entered - values).empty?
        when "number" then entered.to_s if entered.is_a?(Numeric) || entered.is_a?(String)
        when "decimal" then entered.to_s.presence if entered.is_a?(Numeric) || entered.is_a?(String)
        else entered.strip if entered.is_a?(String)
        end
      raise Setting::ValidationError, text("update.failure") if converted.nil?

      converted
    end
end
