# frozen_string_literal: true

# Changes the email address as the web's profile page does: at once, or once the
# link sent to the new address was opened.
class Api::V1::EmailChangesController < Api::V1::BaseController
  include Api::V1::SettingChanges, Api::V1::MobileAppOnly

  before_action :ensure_write_scope
  before_action :ensure_mobile_app
  before_action :set_user

  # POST /api/v1/users/me/email_change
  def create
    email = params[:email].to_s.strip.downcase
    return render_validation_error("This is your address already") if email == @user.email

    is_valid = email.match?(URI::MailTo::EMAIL_REGEXP)
    @user.errors.add(:email, :invalid) unless is_valid
    raise ActiveRecord::RecordInvalid, @user unless is_valid && @user.initiate_email_change(email)

    render "api/v1/current_users/show"
  end

  # POST /api/v1/users/me/email_change/resend
  def resend
    return render_validation_error(t("users.resend_confirmation_email.no_pending_change")) unless @user.resend_confirmation_email

    render "api/v1/current_users/show"
  end
end
