class Settings::HostingsController < ApplicationController
  layout "settings"

  guard_feature unless: -> { self_hosted? }

  before_action :ensure_admin, only: [ :update, :clear_cache, :disconnect_external_assistant ]
  before_action :ensure_instance_settings_manager, only: [ :update, :disconnect_external_assistant ]
  before_action :ensure_super_admin_for_onboarding, only: :update
  before_action :ensure_super_admin, only: :reset_market_data

  def show
    @breadcrumbs = [
      [ t("breadcrumbs.home"), root_path ],
      [ t("breadcrumbs.self_hosting"), nil ]
    ]

    # Determine which providers are currently selected
    exchange_rate_provider = ENV["EXCHANGE_RATE_PROVIDER"].presence || Setting.exchange_rate_provider
    enabled_securities = Setting.enabled_securities_providers

    # Show provider settings if used for FX or enabled for securities
    @show_twelve_data_settings = exchange_rate_provider == "twelve_data" || enabled_securities.include?("twelve_data")
    @show_yahoo_finance_settings = exchange_rate_provider == "yahoo_finance" || enabled_securities.include?("yahoo_finance")
    @show_tiingo_settings = enabled_securities.include?("tiingo")
    @show_eodhd_settings = enabled_securities.include?("eodhd")
    @show_alpha_vantage_settings = enabled_securities.include?("alpha_vantage")
    @show_mansa_settings = enabled_securities.include?("mansa")
    tinkoff_invest_checked = enabled_securities.include?("tinkoff_invest")
    tinkoff_invest_configured = ENV["TINKOFF_INVEST_API_KEY"].present? || Setting.tinkoff_invest_api_key.present?
    @show_tinkoff_invest_settings = tinkoff_invest_checked || enabled_securities.include?("moex_public") || tinkoff_invest_configured
    @tinkoff_invest_moex_only = @show_tinkoff_invest_settings && !tinkoff_invest_checked

    # Only fetch provider data if we're showing the section
    if @show_twelve_data_settings
      twelve_data_provider = Provider::Registry.get_provider(:twelve_data)
      @twelve_data_usage = twelve_data_provider&.usage
      @plan_restricted_securities = Current.family.securities_with_plan_restrictions(provider: "TwelveData")
    end

    if @show_yahoo_finance_settings
      @yahoo_finance_provider = Provider::Registry.get_provider(:yahoo_finance)
      @yahoo_finance_health_status = @yahoo_finance_provider&.health_status || :unknown
    end

    # Property valuation (AVM) providers — usage is shown against their tight
    # monthly request caps when a key is configured
    @rentcast_usage = Provider::Registry.get_provider(:rentcast)&.usage
    @realie_usage = Provider::Registry.get_provider(:realie)&.usage
    @chimnie_usage = Provider::Registry.get_provider(:chimnie)&.usage
    @market_data_refreshable = InstanceSettings.market_data_provider_configured?
    @terrascoutx_usage = Provider::Registry.get_provider(:terrascoutx)&.usage

    load_external_assistant_models
  end

  def update
    change = InstanceSettings::Update.new(
      user: Current.user,
      setting: hosting_params,
      family_params: params[:family].presence || {},
      source: self.class.name
    )
    change.save!
    flash[:alert] = t(".scheduler_sync_failed") if change.scheduler_failed?

    if change.agent_reselect_required?
      redirect_to settings_hosting_path, alert: t("settings.hostings.assistant_settings.external_agent_reselect")
    else
      redirect_to settings_hosting_path, notice: t(".success")
    end
  rescue InstanceSettings::Update::InvalidSyncTime => error
    redirect_to settings_hosting_path, alert: error.message
  rescue Setting::ValidationError => error
    # Preserve user-submitted OpenAI config so the form re-renders with their
    # input intact (issue #1824). The form auto-submits on blur, so a partial
    # entry (e.g. URI base before model) hits validation and would otherwise
    # be wiped because the view reads from the unchanged Setting.* values.
    @openai_uri_base_input = hosting_params[:openai_uri_base] if hosting_params.key?(:openai_uri_base)
    @openai_model_input = hosting_params[:openai_model] if hosting_params.key?(:openai_model)
    @anthropic_base_url_input = hosting_params[:anthropic_base_url] if hosting_params.key?(:anthropic_base_url)
    @anthropic_model_input = hosting_params[:anthropic_model] if hosting_params.key?(:anthropic_model)
    @jev_endpoint_input = hosting_params[:jev_endpoint] if hosting_params.key?(:jev_endpoint)
    @jev_model_input = hosting_params[:jev_model] if hosting_params.key?(:jev_model)
    flash.now[:alert] = error.message
    # Nothing was saved, so reload the agent options from the stored config;
    # otherwise the 422 page shows an empty, disabled agent dropdown.
    load_external_assistant_models
    render :show, status: :unprocessable_entity
  end

  def clear_cache
    DataCacheClearJob.perform_later(Current.family)
    redirect_to settings_hosting_path, notice: t(".cache_cleared")
  end

  def reset_market_data
    case MarketDataResetJob.enqueue_once
    when :queued then redirect_to settings_hosting_path, notice: t(".market_data_reset")
    when :already_queued then redirect_to settings_hosting_path, notice: t(".market_data_reset_already_queued")
    else redirect_to settings_hosting_path, alert: t(".market_data_reset_failed")
    end
  end

  def disconnect_external_assistant
    InstanceSettings::Update.disconnect_external_assistant!(Current.family)
    redirect_to settings_hosting_path, notice: t(".external_assistant_disconnected")
  rescue => e
    Rails.logger.error("[External Assistant] Disconnect failed: #{e.message}")
    redirect_to settings_hosting_path, alert: t("settings.hostings.update.failure")
  end

  private
    # Strong parameters for the self-hosting settings form.
    def hosting_params
      return ActionController::Parameters.new unless params.key?(:setting)
      params.require(:setting).permit(:onboarding_state, :require_email_confirmation, :invite_only_default_family_id, :demo_family_refresh_enabled, :demo_family_refresh_family_id, :brand_fetch_client_id, :brand_fetch_high_res_logos, :merchant_logo_fetch_enabled, :twelve_data_api_key, :tiingo_api_key, :eodhd_api_key, :alpha_vantage_api_key, :tinkoff_invest_api_key, :mansa_api_key, :rentcast_api_key, :realie_api_key, :chimnie_api_key, :terrascoutx_api_key, :openai_access_token, :openai_uri_base, :openai_model, :openai_json_mode, :anthropic_access_token, :anthropic_base_url, :anthropic_model, :jev_api_key, :jev_endpoint, :jev_model, :llm_provider, :llm_context_window, :llm_max_response_tokens, :llm_max_items_per_call, :openai_request_timeout, :ai_response_timeout, :ai_health_probe_timeout, :exchange_rate_provider, :securities_provider, :syncs_include_pending, :auto_sync_enabled, :auto_sync_time, :market_data_sync_enabled, :market_data_sync_time, :page_cache_days, :page_cache_max_mb, :page_cache_cooldown_minutes, :external_assistant_url, :external_assistant_token, :external_assistant_model, securities_providers: [])
    end

    def load_external_assistant_models
      @external_assistant_models = []
      @external_assistant_catalog_error = nil
      return unless Current.family.effective_assistant_type == "external"

      config = Assistant::External.config
      return unless config.url.present? && config.token.present?

      # Rendered synchronously, so keep a stalled gateway from holding the page.
      @external_assistant_models = Assistant::External::ModelCatalog.new(
        url: config.url,
        token: config.token,
        open_timeout: 3,
        read_timeout: 5
      ).models
    rescue Assistant::External::ModelCatalog::Error => error
      @external_assistant_catalog_error = error.message
    end

    def ensure_admin
      redirect_to settings_hosting_path, alert: t(".not_authorized") unless Current.user.admin?
    end

    # Everything under params[:setting] is stored in the global Setting and
    # applies to every family; params[:family] only touches Current.family.
    def ensure_instance_settings_manager
      return unless action_name == "disconnect_external_assistant" || params.key?(:setting)
      redirect_to settings_hosting_path, alert: t(".not_authorized") unless Current.user.manages_instance_settings?
    end

    def ensure_super_admin
      redirect_to settings_hosting_path, alert: t("settings.hostings.not_authorized") unless Current.user.super_admin?
    end

    def ensure_super_admin_for_onboarding
      onboarding_params = %i[onboarding_state invite_only_default_family_id demo_family_refresh_enabled demo_family_refresh_family_id]
      return unless onboarding_params.any? { |p| hosting_params.key?(p) }
      redirect_to settings_hosting_path, alert: t(".not_authorized") unless Current.user.super_admin?
    end
end
