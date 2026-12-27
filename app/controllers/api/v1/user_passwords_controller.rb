# frozen_string_literal: true

class Api::V1::UserPasswordsController < Api::V1::BaseController
  include Api::V1::SettingChanges, Api::V1::MobileAppOnly

  before_action :ensure_write_scope
  before_action :ensure_mobile_app
  before_action :set_user
  before_action :ensure_password_change_allowed

  # Signs out everywhere, this app included, and answers with its new sign-in.
  # PATCH /api/v1/users/me/password
  def update
    # Looked up first: without a device there would be nobody to sign in again
    device = @user.mobile_devices.find(doorkeeper_token.mobile_device_id)
    attributes = {
      password: params[:password].to_s,
      password_confirmation: params[:password_confirmation].to_s,
      password_challenge: params[:current_password]
    }
    raise ActiveRecord::RecordInvalid, @user unless @user.change_password(attributes, request: request)

    no_store
    render_json(device.issue_token!(password_fingerprint: @user.password_fingerprint))
  rescue User::InactiveError, User::StaleCredentialsError
    render_unauthorized
  end

  private

    def ensure_password_change_allowed
      return if AuthConfig.local_login_allowed_for?(@user)

      render_forbidden(t("passwords.disabled"), code: "password_managed_elsewhere")
    end
end
