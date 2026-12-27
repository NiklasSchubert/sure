# Users of every role, signed in with the mobile app or an API key.
module SettingsApiTestHelper
  extend ActiveSupport::Concern

  include AccountApiTestHelper

  included do
    setup do
      MobileDevice.instance_variable_set(:@shared_oauth_application, nil)
      @admin = users(:family_admin)
      @member = users(:family_member)
      @super_admin = users(:sure_support_staff)
      @family = @admin.family
      @guest = @family.users.create!(email: "guest@example.com", password: user_password_test, role: "guest", onboarded_at: Time.current)
    end

    teardown { MobileDevice.instance_variable_set(:@shared_oauth_application, nil) }
  end

  private

    def app_headers(user, scopes: "read_write", application: MobileDevice.shared_oauth_application)
      token = Doorkeeper::AccessToken.create!(application: application, resource_owner_id: user.id, scopes: scopes)
      { "Authorization" => "Bearer #{token.plaintext_token}" }
    end

    def key_headers(user, scope = "read_write")
      { "X-Api-Key" => create_api_key(user, scope).plain_key }
    end

    def other_client_headers(user)
      other_client = Doorkeeper::Application.create!(name: "Other", redirect_uri: "https://example.com/callback", scopes: "read read_write")
      app_headers(user, application: other_client)
    end

    def self_host
      Rails.configuration.stubs(:app_mode).returns("self_hosted".inquiry)
    end
end
