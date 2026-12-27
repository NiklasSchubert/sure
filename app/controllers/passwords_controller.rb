class PasswordsController < ApplicationController
  before_action :ensure_password_change_allowed

  def edit
  end

  def update
    if Current.user.change_password(password_params, request: request, actor: Current.true_user, kept_session: Current.session)
      redirect_to root_path, notice: t(".success")
    else
      render :edit, status: :unprocessable_entity
    end
  rescue ActiveRecord::ActiveRecordError
    render :edit, status: :unprocessable_entity
  end

  private

    # Mirrors the local login policy: when only SSO is allowed, a local
    # password could not be used to sign in, so it must not be set here
    # either. Super admins keep this page under the local admin override,
    # since that override is exactly what lets them sign in with a password.
    def ensure_password_change_allowed
      return if AuthConfig.local_login_allowed_for?(Current.user)

      redirect_to root_path, alert: t("passwords.disabled")
    end

    def password_params
      params.require(:user).permit(:password, :password_confirmation, :password_challenge)
    end
end
