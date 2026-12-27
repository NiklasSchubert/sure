# Requests signed in with the mobile app itself, for endpoints that refuse API
# keys and other OAuth clients.
module MobileAppTestHelper
  extend ActiveSupport::Concern
  include AccountApiTestHelper

  included do
    # It would outlive the row, which each test rolls back
    setup { MobileDevice.instance_variable_set(:@shared_oauth_application, nil) }
    teardown { MobileDevice.instance_variable_set(:@shared_oauth_application, nil) }
  end

  private

    def sign_in_app(user, scopes: "read_write", application: MobileDevice.shared_oauth_application)
      device = user.mobile_devices.create!(device_id: SecureRandom.hex(8), device_name: "Phone", device_type: "android")
      token = Doorkeeper::AccessToken.create!(
        application: application, resource_owner_id: user.id, mobile_device_id: device.id, scopes: scopes, expires_in: 1.hour
      )
      bearer(token.plaintext_token)
    end

    def bearer(token)
      { "Authorization" => "Bearer #{token}" }
    end

    # Sends the request of the block without a sign-in, with a read token if it
    # writes, with an API key and with another OAuth client.
    # @yieldparam headers the credentials to send
    def assert_only_for_mobile_app(user, writes: true)
      yield({})
      assert_response :unauthorized

      if writes
        yield sign_in_app(user, scopes: "read")
        assert_api_error :forbidden, "insufficient_scope"
      end

      other_client = Doorkeeper::Application.create_with(confidential: false, scopes: "read_write")
        .find_or_create_by!(name: "Other client", redirect_uri: "https://example.com/callback")
      [ { "X-Api-Key" => create_api_key(user).plain_key }, sign_in_app(user, application: other_client) ].each do |headers|
        yield headers
        assert_api_error :forbidden, "app_sign_in_required"
      end
    end
end
