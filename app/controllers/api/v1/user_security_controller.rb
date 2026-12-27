# frozen_string_literal: true

# How the signed-in user signs in, for the page that changes it.
class Api::V1::UserSecurityController < Api::V1::BaseController
  include Api::V1::SettingChanges, Api::V1::MobileAppOnly, DemoMfaRestriction

  before_action :ensure_read_scope
  before_action :ensure_mobile_app
  before_action :set_user

  # GET /api/v1/users/me/security
  def show
    render_json({
      has_password: @user.has_local_password?,
      password_changeable: AuthConfig.local_login_allowed_for?(@user),
      two_factor_enabled: @user.otp_required?,
      two_factor_available: !demo_family_mfa_restricted?,
      sso_identities: @user.oidc_identities.order(:provider).map { |identity| identity_json(identity) },
      sso_disconnectable: @user.can_disconnect_sso_identity?
    })
  end

  private

    def identity_json(identity)
      {
        id: identity.id,
        name: identity.provider_config&.dig(:label) || identity.provider.titleize,
        email: identity.info&.dig("email"),
        last_used_at: identity.last_authenticated_at&.iso8601
      }
    end
end
