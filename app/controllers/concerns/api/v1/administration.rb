# frozen_string_literal: true

# For the settings the web shows to admins of the household only.
module Api::V1::Administration
  extend ActiveSupport::Concern

  include Api::V1::SettingChanges, Api::V1::MobileAppOnly

  private

    def ensure_admin
      render_forbidden("Only an admin can do this") unless current_resource_owner.admin?
    end

    def ensure_super_admin
      render_forbidden("Only a super admin can do this") unless current_resource_owner.super_admin?
    end

    def ensure_self_hosted
      return if Rails.configuration.app_mode.self_hosted?

      render_forbidden("Only a self-hosted server has these settings", code: "feature_disabled")
    end
end
