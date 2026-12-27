# frozen_string_literal: true

class Settings::SsoIdentitiesController < ApplicationController
  layout "settings"

  def destroy
    @identity = Current.user.oidc_identities.find(params[:id])

    if Current.user.disconnect_sso_identity(@identity, request: request)
      redirect_to settings_security_path, notice: t(".success", provider: @identity.provider)
    else
      redirect_to settings_security_path, alert: t(".cannot_unlink_last")
    end
  end
end
