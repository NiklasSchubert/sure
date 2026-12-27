# Saves what the self-hosting form or an app submits. The caller has checked who
# may change it: `setting` is global and applies to every family, `family_params`
# only to the user's own.
class InstanceSettings::Update
  # Minimum accepted value for each configurable numeric LLM field
  LLM_NUMERIC_MINIMUMS = {
    llm_context_window: 256,
    llm_max_response_tokens: 64,
    llm_max_items_per_call: 1,
    openai_request_timeout: Provider::Openai::MIN_REQUEST_TIMEOUT,
    ai_response_timeout: Chat::MIN_RESPONSE_TIMEOUT.to_i,
    ai_health_probe_timeout: 1
  }.freeze

  # What a form shows in place of a stored secret
  UNCHANGED_SECRET = "********"
  private_constant :UNCHANGED_SECRET

  class InvalidSyncTime < Setting::ValidationError; end

  def self.disconnect_external_assistant!(family)
    Setting.external_assistant_url = nil
    Setting.external_assistant_token = nil
    Setting.external_assistant_model = nil
    Setting.external_assistant_agent_id = nil
    family.update!(assistant_type: "builtin") unless ENV["ASSISTANT_TYPE"].present?
  end

  # @param setting [#key?, #[]] form values: "1" and "0" for switches, "********" for an unchanged secret
  # @param source [String] who asks, for the debug log
  def initialize(user:, setting: {}, family_params: {}, source: self.class.name)
    @user = user
    @setting = setting.reject { |_, entered| entered.to_s.strip == UNCHANGED_SECRET }
    @family_params = family_params
    @source = source
    @scheduler_failed = false
    @agent_reselect_required = false
  end

  # Whether the settings were saved but not applied to the sync schedule
  def scheduler_failed? = @scheduler_failed

  # Whether the connection changed and the old agent must be reselected
  def agent_reselect_required? = @agent_reselect_required

  # Saves in order and stops at the first value it refuses.
  # @raise [Setting::ValidationError]
  def save!
    update_sign_up
    update_demo_refresh
    update_email_confirmation_and_default_family
    update_logos
    update_market_data_providers
    update_sync
    update_market_data_sync
    update_openai
    update_anthropic
    update_llm_provider
    update_jev
    update_page_cache
    update_llm_budget
    @agent_reselect_required = update_external_assistant_settings!
    update_assistant_type
    update_categorization_provider
    update_categorization_tuning
  end

  private
    attr_reader :user, :setting, :family_params, :source

    def update_sign_up
      if setting.key?(:onboarding_state)
        onboarding_state = setting[:onboarding_state].to_s
        Setting.onboarding_state = onboarding_state
      end
    end

    def update_demo_refresh
      if setting.key?(:demo_family_refresh_enabled) || setting.key?(:demo_family_refresh_family_id)
        if setting.key?(:demo_family_refresh_family_id)
          family_id = setting[:demo_family_refresh_family_id].presence
          demo_email = Rails.application.config_for(:demo).with_indifferent_access.fetch(:email)
          unless family_id.nil? || User.admin.exists?(family_id: family_id, email: demo_email) && !User.super_admin.exists?(family_id: family_id)
            raise Setting::ValidationError, I18n.t("settings.hostings.update.invalid_demo_family")
          end
          if family_id.nil? && Setting.demo_family_refresh_enabled && setting[:demo_family_refresh_enabled] != "0"
            raise Setting::ValidationError, I18n.t("settings.hostings.update.select_demo_family")
          end
          Setting.demo_family_refresh_family_id = family_id
        end
        if setting.key?(:demo_family_refresh_enabled)
          if setting[:demo_family_refresh_enabled] == "1" && Setting.demo_family_refresh_family_id.blank?
            raise Setting::ValidationError, I18n.t("settings.hostings.update.select_demo_family")
          end
          Setting.demo_family_refresh_enabled = setting[:demo_family_refresh_enabled] == "1"
        end
      end
    end

    def update_email_confirmation_and_default_family
      if setting.key?(:require_email_confirmation)
        Setting.require_email_confirmation = setting[:require_email_confirmation]
      end

      if setting.key?(:invite_only_default_family_id)
        value = setting[:invite_only_default_family_id].presence
        Setting.invite_only_default_family_id = value
      end
    end

    def update_logos
      if setting.key?(:brand_fetch_client_id)
        Setting.brand_fetch_client_id = setting[:brand_fetch_client_id]
      end

      if setting.key?(:brand_fetch_high_res_logos)
        Setting.brand_fetch_high_res_logos = setting[:brand_fetch_high_res_logos] == "1"
      end

      if setting.key?(:merchant_logo_fetch_enabled)
        Setting.merchant_logo_fetch_enabled = setting[:merchant_logo_fetch_enabled] == "1"
      end
    end

    def update_market_data_providers
      update_encrypted_setting(:twelve_data_api_key)

      if setting.key?(:exchange_rate_provider)
        Setting.exchange_rate_provider = setting[:exchange_rate_provider]
      end

      if setting.key?(:securities_provider)
        Setting.securities_provider = setting[:securities_provider]
      end

      if setting.key?(:securities_providers)
        new_providers = Array(setting[:securities_providers]).reject(&:blank?) & Security.valid_price_providers
        old_providers = Setting.enabled_securities_providers

        Setting.securities_providers = new_providers.join(",")

        Setting.securities_provider = "" if new_providers.empty?

        # Mark securities linked to removed providers as offline so they aren't
        # silently queried against an incompatible fallback provider (e.g. MFAPI
        # scheme codes sent to TwelveData). The price_provider is preserved so
        # provider_status can report :provider_unavailable.
        removed = old_providers - new_providers
        removed.each do |removed_provider|
          Security.where(price_provider: removed_provider, offline: false)
                  .in_batches.update_all(offline: true, offline_reason: "provider_disabled")
        end

        # Bring securities back online when their provider is re-enabled — but only
        # those that were taken offline by a provider toggle, not by health checks.
        added = new_providers - old_providers
        added.each do |added_provider|
          Security.where(price_provider: added_provider, offline: true, offline_reason: "provider_disabled")
                  .in_batches.update_all(offline: false, offline_reason: nil, failed_fetch_count: 0, failed_fetch_at: nil)
        end
      end

      update_encrypted_setting(:tiingo_api_key)
      update_encrypted_setting(:eodhd_api_key)
      update_encrypted_setting(:alpha_vantage_api_key)
      update_encrypted_setting(:tinkoff_invest_api_key)
      update_encrypted_setting(:mansa_api_key)
      update_encrypted_setting(:rentcast_api_key)
      update_encrypted_setting(:realie_api_key)
      update_encrypted_setting(:chimnie_api_key)
      update_encrypted_setting(:terrascoutx_api_key)
    end

    def update_sync
      if setting.key?(:syncs_include_pending)
        Setting.syncs_include_pending = setting[:syncs_include_pending] == "1"
      end

      sync_settings_changed = false

      if setting.key?(:auto_sync_enabled)
        Setting.auto_sync_enabled = setting[:auto_sync_enabled] == "1"
        sync_settings_changed = true
      end

      if setting.key?(:auto_sync_time)
        time_value = setting[:auto_sync_time]
        unless Setting.valid_auto_sync_time?(time_value)
          raise InvalidSyncTime, I18n.t("settings.hostings.update.invalid_sync_time")
        end

        Setting.auto_sync_time = time_value
        Setting.auto_sync_timezone = current_user_timezone
        sync_settings_changed = true
      end

      if sync_settings_changed
        sync_auto_sync_scheduler!
      end
    end

    def update_market_data_sync
      market_data_sync_settings_changed = false

      if setting.key?(:market_data_sync_enabled)
        Setting.market_data_sync_enabled = setting[:market_data_sync_enabled] == "1"
        market_data_sync_settings_changed = true
      end

      if setting.key?(:market_data_sync_time)
        time_value = setting[:market_data_sync_time]
        unless Setting.valid_auto_sync_time?(time_value)
          raise InvalidSyncTime, I18n.t("settings.hostings.update.invalid_sync_time")
        end

        Setting.market_data_sync_time = time_value
        Setting.market_data_sync_timezone = current_user_timezone
        market_data_sync_settings_changed = true
      end

      if market_data_sync_settings_changed
        sync_market_data_scheduler!
      end
    end

    def update_openai
      update_encrypted_setting(:openai_access_token)

      # Validate OpenAI configuration before updating
      if setting.key?(:openai_uri_base) || setting.key?(:openai_model)
        Setting.validate_openai_config!(
          uri_base: setting[:openai_uri_base],
          model: setting[:openai_model]
        )
      end

      if setting.key?(:openai_uri_base)
        Setting.openai_uri_base = setting[:openai_uri_base]
      end

      if setting.key?(:openai_model)
        Setting.openai_model = setting[:openai_model]
      end

      if setting.key?(:openai_json_mode)
        Setting.openai_json_mode = setting[:openai_json_mode].presence
      end
    end

    def update_anthropic
      update_encrypted_setting(:anthropic_access_token)

      if setting.key?(:anthropic_base_url)
        raw_base_url = setting[:anthropic_base_url].to_s.strip
        if raw_base_url.blank?
          Setting.anthropic_base_url = nil
        else
          parsed = URI.parse(raw_base_url) rescue nil
          unless parsed.is_a?(URI::HTTP)
            raise Setting::ValidationError, I18n.t("settings.hostings.update.invalid_anthropic_base_url")
          end
          # A custom Anthropic-compatible endpoint requires a model — Provider::Anthropic
          # raises without one. Validate the pair together (mirrors the OpenAI branch), using
          # the submitted model when present so a blanked model field is caught too.
          effective_model =
            if setting.key?(:anthropic_model)
              setting[:anthropic_model].to_s.strip
            else
              Setting.anthropic_model.to_s.strip
            end
          if effective_model.blank?
            raise Setting::ValidationError, I18n.t("settings.hostings.update.anthropic_model_required_for_base_url")
          end
          Setting.anthropic_base_url = raw_base_url
        end
      end

      if setting.key?(:anthropic_model)
        Setting.anthropic_model = setting[:anthropic_model].presence
      end
    end

    def update_llm_provider
      if setting.key?(:llm_provider)
        provider = setting[:llm_provider].to_s
        if %w[openai anthropic].include?(provider)
          Setting.llm_provider = provider
        end
      end
    end

    def update_jev
      update_encrypted_setting(:jev_api_key)

      if setting.key?(:jev_endpoint)
        raw_endpoint = setting[:jev_endpoint].to_s.strip
        stored_endpoint = Setting.jev_endpoint
        if stored_endpoint.present? && raw_endpoint == Provider::Jev.redacted_endpoint(stored_endpoint)
          # The field shows the stored endpoint redacted, and auto-submits on
          # blur, so this is the page echoing it back, not a change. Saving it
          # would strip the credentials the operator put in the URL.
        elsif raw_endpoint.blank?
          Setting.jev_endpoint = nil
        else
          # Provider::Jev owns the rule so settings, JEV_ENDPOINT and eval-time
          # construction cannot drift apart; here a rejection only becomes a
          # message instead of a 500.
          unless Provider::Jev.endpoint_allowed?(raw_endpoint)
            raise Setting::ValidationError, I18n.t("settings.hostings.update.invalid_jev_endpoint")
          end
          Setting.jev_endpoint = raw_endpoint
        end
      end

      if setting.key?(:jev_model)
        Setting.jev_model = setting[:jev_model].presence
      end
    end

    def update_page_cache
      Setting::PAGE_CACHE_SETTINGS.each do |key, (range, _default)|
        next unless setting.key?(key) && Setting.page_cache_env_value(key).nil?

        raw = setting[key].to_s.strip
        value = raw.presence && (Integer(raw, 10) rescue nil)
        if raw.present? && !range.cover?(value)
          raise Setting::ValidationError, I18n.t("settings.hostings.update.invalid_#{key}", minimum: range.min, maximum: range.max)
        end
        Setting.public_send("#{key}=", value)
      end
    end

    def update_llm_budget
      LLM_NUMERIC_MINIMUMS.each do |key, minimum|
        next unless setting.key?(key)
        raw = setting[key].to_s.strip
        if raw.blank?
          Setting.public_send("#{key}=", nil)
          next
        end
        parsed = Integer(raw, 10) rescue nil
        if parsed.nil? || parsed < minimum
          scope = key == :llm_max_items_per_call ? "llm_provider_selector" : "openai_settings"
          label = I18n.t("settings.hostings.#{scope}.#{key.to_s.delete_prefix("llm_")}_label")
          raise Setting::ValidationError, I18n.t("settings.hostings.update.invalid_llm_budget", field: label, minimum: minimum)
        end
        Setting.public_send("#{key}=", parsed)
      end
    end

    # Validates the submitted endpoint, token and agent together before any of
    # them is written, so a rejected change leaves the stored config untouched.
    # Returns true when the connection changed and the old agent must be reselected.
    def update_external_assistant_settings!
      keys = %i[external_assistant_url external_assistant_token external_assistant_model]
      return false unless keys.any? { |key| setting.key?(key) }

      current = Assistant::External.config
      url = ENV["EXTERNAL_ASSISTANT_URL"].presence || submitted_external_assistant_url(current.url)
      token = ENV["EXTERNAL_ASSISTANT_TOKEN"].presence || submitted_external_assistant_token(current.token)
      connection_changed = url != current.url || token != current.token

      model_submitted = setting.key?(:external_assistant_model)
      model = model_submitted ? setting[:external_assistant_model].presence : Setting.external_assistant_model.presence
      raise Setting::ValidationError, I18n.t("settings.hostings.assistant_settings.external_agent_required") if model_submitted && model.blank?

      reselect = false
      if model_submitted
        unless external_assistant_model_ids(url, token).include?(model)
          raise Setting::ValidationError, I18n.t("settings.hostings.assistant_settings.external_agent_invalid") unless connection_changed

          # The agent list on the page came from the previous connection. Save
          # the new connection, but never pair it with an agent it does not offer.
          model = nil
          reselect = true
        end
      elsif connection_changed && model.present? && ENV["EXTERNAL_ASSISTANT_MODEL"].blank?
        available = begin
          external_assistant_model_ids(url, token)
        rescue Setting::ValidationError
          []
        end
        unless available.include?(model)
          model = nil
          reselect = true
        end
      end

      Setting.transaction do
        Setting.external_assistant_url = setting[:external_assistant_url] if setting.key?(:external_assistant_url)
        update_encrypted_setting(:external_assistant_token)
        if model_submitted || reselect
          Setting.external_assistant_model = model
          Setting.external_assistant_agent_id = nil
        end
      end

      reselect
    end

    def submitted_external_assistant_url(current_url)
      return current_url unless setting.key?(:external_assistant_url)

      setting[:external_assistant_url].presence
    end

    def submitted_external_assistant_token(current_token)
      return current_token unless setting.key?(:external_assistant_token)

      setting[:external_assistant_token].to_s.strip.presence
    end

    def external_assistant_model_ids(url, token)
      Assistant::External::ModelCatalog.new(url: url, token: token).models.pluck(:id)
    rescue Assistant::External::ModelCatalog::Error => error
      raise Setting::ValidationError, I18n.t("settings.hostings.assistant_settings.agent_discovery_error", error: error.message)
    end

    # Family-scoped, like assistant_type: it decides whose transaction data is
    # sent to Jev. Guarded by the preview gate because the selector that submits
    # it is only rendered for opted-in users.
    def update_categorization_provider
      return unless family_params.present? && family_params[:categorization_provider].present?
      return if ENV["CATEGORIZATION_PROVIDER"].present?
      return unless user.preview_features_enabled?

      provider = family_params[:categorization_provider]
      return unless Family::CATEGORIZATION_PROVIDERS.include?(provider)

      user.family.update!(categorization_provider: provider)
    end

    # Family-scoped like categorization_provider. Validated here rather than
    # leaning on the DB check constraint, which would surface as a 500 instead
    # of the inline error the rest of this form gives.
    def update_categorization_tuning
      return unless family_params.present?
      return unless user.preview_features_enabled?

      updates = {}

      if family_params[:categorization_confidence_threshold].present? && ENV["CATEGORIZATION_CONFIDENCE_THRESHOLD"].blank?
        updates[:categorization_confidence_threshold] = unit_interval!(
          family_params[:categorization_confidence_threshold],
          I18n.t("settings.hostings.categorization_provider_selector.confidence_threshold_label")
        )
      end

      if family_params[:categorization_shadow_rate].present? && ENV["CATEGORIZATION_SHADOW_RATE"].blank?
        updates[:categorization_shadow_rate] = unit_interval!(
          family_params[:categorization_shadow_rate],
          I18n.t("settings.hostings.categorization_provider_selector.shadow_rate_label")
        )
      end

      user.family.update!(updates) if updates.any?
    end

    def unit_interval!(raw, field_label)
      value = Float(raw.to_s.strip) rescue nil

      if value.nil? || value.negative? || value > 1
        raise Setting::ValidationError,
              I18n.t("settings.hostings.update.invalid_categorization_rate", field: field_label)
      end

      value
    end

    def update_assistant_type
      return unless family_params.present? && family_params[:assistant_type].present?
      return if ENV["ASSISTANT_TYPE"].present?

      assistant_type = family_params[:assistant_type]
      user.family.update!(assistant_type: assistant_type) if Family::ASSISTANT_TYPES.include?(assistant_type)
    end

    def sync_auto_sync_scheduler!
      AutoSyncScheduler.sync!
    rescue StandardError => error
      Rails.logger.error("[AutoSyncScheduler] Failed to sync scheduler: #{error.message}")
      Rails.logger.error(error.backtrace.join("\n"))
      @scheduler_failed = true
    end

    def sync_market_data_scheduler!
      MarketDataScheduler.sync!
    rescue StandardError => error
      Rails.logger.error("[MarketDataScheduler] Failed to sync scheduler: #{error.message}")
      Rails.logger.error(error.backtrace.join("\n"))
      MarketDataScheduler.capture_sync_failure(error, source: source, user: user)
      @scheduler_failed = true
    end

    def update_encrypted_setting(param_key)
      return unless setting.key?(param_key)

      # A blank submission is an explicit request to clear the key
      Setting.public_send(:"#{param_key}=", setting[param_key].to_s.strip.presence)
    end

    def current_user_timezone
      user.family&.timezone.presence || "UTC"
    end
end
