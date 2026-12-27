# frozen_string_literal: true

class Api::V1::UserSsoIdentitiesController < Api::V1::BaseController
  include Api::V1::SettingChanges, Api::V1::MobileAppOnly

  before_action :ensure_write_scope
  before_action :ensure_mobile_app
  before_action :set_user

  # DELETE /api/v1/users/me/sso_identities/:id
  def destroy
    raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

    identity = @user.oidc_identities.find(params[:id])
    return head :no_content if @user.disconnect_sso_identity(identity, request: request)

    render_json({
      error: "last_sign_in_method",
      message: t("settings.sso_identities.destroy.cannot_unlink_last")
    }, status: :unprocessable_entity)
  end
end
