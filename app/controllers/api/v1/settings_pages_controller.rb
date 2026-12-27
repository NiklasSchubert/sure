# frozen_string_literal: true

# The web's settings pages that the signed-in user may open, with the same
# conditions as the web's navigation.
class Api::V1::SettingsPagesController < Api::V1::BaseController
  before_action :ensure_read_scope

  # GET /api/v1/settings_pages
  def index
    render_json({ settings_pages: [ *everyone_pages, *payment_page, *admin_pages, *super_admin_pages, *information_pages ] })
  end

  private

    def everyone_pages
      [ page("security", settings_security_path) ]
    end

    def payment_page
      return [] if self_hosted? || !current_resource_owner.family.can_manage_subscription?

      [ page("payment", settings_payment_path) ]
    end

    def admin_pages
      return [] unless current_resource_owner.admin?

      [
        page("bank_sync", settings_providers_path),
        page("ai_prompts", settings_ai_prompts_path),
        page("classifier", settings_classifier_path),
        page("llm_usage", settings_llm_usage_path),
        page("api_keys", settings_api_keys_path),
        page("mcp", settings_mcp_path),
        *([ page("self_hosting", settings_hosting_path) ] if self_hosted?)
      ]
    end

    def super_admin_pages
      return [] unless current_resource_owner.super_admin?

      [
        page("users", admin_users_path),
        page("sso_providers", admin_sso_providers_path),
        page("system_health", admin_system_health_path),
        page("background_jobs", settings_background_jobs_path),
        page("debug", settings_debug_path)
      ]
    end

    def information_pages
      [ page("guides", settings_guides_path), page("whats_new", changelog_path), page("feedback", feedback_path) ]
    end

    def page(key, path)
      { key: key, label: t("settings.settings_nav.#{key}_label"), path: path }
    end

    def self_hosted?
      Rails.configuration.app_mode.self_hosted?
    end
end
