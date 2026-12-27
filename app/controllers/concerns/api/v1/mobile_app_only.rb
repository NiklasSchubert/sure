# frozen_string_literal: true

# For what could take over an account or the instance: only a sign-in with
# the mobile app itself may do it, not an API key or another OAuth client.
module Api::V1::MobileAppOnly
  extend ActiveSupport::Concern

  private

    def ensure_mobile_app
      return if doorkeeper_token&.application_id == MobileDevice.shared_oauth_application.id

      render_json({
        error: "app_sign_in_required",
        message: "Only the mobile app can do this, signed in without an API key"
      }, status: :forbidden)
    end
end
