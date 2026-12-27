# frozen_string_literal: true

require "test_helper"

class Api::V1::UserSecurityControllerTest < ActionDispatch::IntegrationTest
  include MobileAppTestHelper

  test "tells how the user signs in, without any secret" do
    user = users(:family_admin)
    user.setup_mfa!
    user.enable_mfa!

    show user

    body = response.parsed_body
    assert_equal [ true, true, true, true, true ], body.values_at(
      "has_password", "password_changeable", "two_factor_enabled", "two_factor_available", "sso_disconnectable"
    )
    identity = oidc_identities(:bob_google)
    assert_equal [ {
      "id" => identity.id, "name" => "Openid Connect", "email" => "bob@bobdylan.com", "last_used_at" => identity.last_authenticated_at.iso8601
    } ], body["sso_identities"]
    [ user.otp_secret, user.password_digest, identity.uid, *user.otp_backup_codes ].each do |secret|
      assert_not_includes response.body, secret
    end
  end

  test "a secret that is not confirmed does not count" do
    users(:family_member).setup_mfa!

    show users(:family_member)

    assert_equal false, response.parsed_body["two_factor_enabled"]
  end

  test "a user without a password cannot disconnect the last identity" do
    show users(:sso_only)

    assert_equal [ false, false ], response.parsed_body.values_at("has_password", "sso_disconnectable")
  end

  test "passwords cannot be changed where only SSO signs in, but by a super admin with the override" do
    AuthConfig.stubs(:local_login_enabled?).returns(false)
    AuthConfig.stubs(:local_admin_override_enabled?).returns(true)

    { family_admin: false, sure_support_staff: true }.each do |name, is_changeable|
      show users(name)
      assert_equal is_changeable, response.parsed_body["password_changeable"]
    end
  end

  test "is open to guests" do
    show users(:intro_user)
  end

  test "is only for the mobile app" do
    assert_only_for_mobile_app(users(:family_admin), writes: false) do |headers|
      get api_v1_current_user_security_url, headers: headers
    end
  end

  private

    def show(user)
      get api_v1_current_user_security_url, headers: sign_in_app(user)
      assert_response :success
    end
end
