# frozen_string_literal: true

require "test_helper"

class Api::V1::UserSsoIdentitiesControllerTest < ActionDispatch::IntegrationTest
  include MobileAppTestHelper

  setup do
    @user = users(:family_admin)
    @headers = sign_in_app(@user)
    @identity = oidc_identities(:bob_google)
  end

  test "disconnects and records it" do
    disconnect @identity

    assert_response :no_content
    assert_not OidcIdentity.exists?(@identity.id)
    assert SsoAuditLog.exists?(user: @user, event_type: "unlink", provider: "openid_connect")
  end

  test "keeps the only way to sign in" do
    identity = oidc_identities(:sso_only_identity)
    @headers = sign_in_app(users(:sso_only))

    disconnect identity
    assert_api_error :unprocessable_entity, "last_sign_in_method"
    assert OidcIdentity.exists?(identity.id)

    users(:sso_only).oidc_identities.create!(provider: "github", uid: "sso")
    disconnect identity
    assert_response :no_content
  end

  test "identities of others are not found" do
    [ oidc_identities(:jakob_google), "nobody" ].each do |identity|
      assert_no_difference("OidcIdentity.count") { disconnect identity }
      assert_response :not_found
    end
  end

  test "is only for the mobile app" do
    assert_no_difference "OidcIdentity.count" do
      assert_only_for_mobile_app(@user) do |headers|
        @headers = headers
        disconnect @identity
      end
    end
  end

  private

    def disconnect(identity)
      delete api_v1_current_user_sso_identity_url(identity), headers: @headers
    end
end
