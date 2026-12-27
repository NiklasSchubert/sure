# frozen_string_literal: true

# Two-factor sign-in of the signed-in user. A secret that was not confirmed yet
# is never asked for when signing in.
class Api::V1::UserTwoFactorController < Api::V1::BaseController
  include Api::V1::SettingChanges, Api::V1::MobileAppOnly, DemoMfaRestriction

  before_action :ensure_write_scope
  before_action :ensure_mobile_app
  before_action :set_user
  before_action :ensure_local_password
  before_action :ensure_enrollment_allowed, except: :disable
  before_action :no_store

  # POST /api/v1/users/me/two_factor/setup
  def setup
    return render_refusal(:already_enabled) unless @user.prepare_mfa_setup!

    render_json({ secret: @user.otp_secret, otpauth_url: @user.provisioning_uri })
  end

  # POST /api/v1/users/me/two_factor/confirm
  def confirm
    backup_codes = @user.confirm_mfa_setup!(password: params[:password].to_s, code: params[:code].to_s, request: request)
    render_json({ backup_codes: backup_codes })
  rescue User::MfaSetupRefused => refusal
    render_refusal(refusal.reason)
  end

  # POST /api/v1/users/me/two_factor/disable
  def disable
    return head :no_content if @user.turn_off_mfa(password: params[:password].to_s, request: request)

    render_refusal(:invalid_password)
  end

  private

    def ensure_local_password
      return if @user.has_local_password?

      render_forbidden(t("mfa.local_password_required"), code: "local_password_required")
    end

    def ensure_enrollment_allowed
      return unless demo_family_mfa_restricted?

      render_forbidden(t("mfa.demo_family_restricted"), code: "demo_family_restricted")
    end

    def render_refusal(reason)
      status = reason == :already_enabled ? :conflict : :unprocessable_entity
      render_json({ error: reason, message: t("mfa.create.#{reason}") }, status: status)
    end
end
