# frozen_string_literal: true

require "test_helper"

class Api::V1::UserPasswordsControllerTest < ActionDispatch::IntegrationTest
  include MobileAppTestHelper

  NEW_PASSWORD = "a new passphrase 42"

  setup do
    @user = users(:family_member)
    @headers = sign_in_app(@user)
  end

  test "changes the password and signs out everywhere but here" do
    web_session = @user.sessions.create!
    other_phone = sign_in_app(@user)
    api_key = create_api_key(@user)
    others_session = users(:family_admin).sessions.create!

    change_password

    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert @user.reload.authenticate(NEW_PASSWORD)
    assert SecurityAuditLog.exists?(user: @user, event_type: "password_changed")
    assert_not Session.exists?(web_session.id)
    assert Session.exists?(others_session.id)

    tokens = response.parsed_body
    assert_equal %w[access_token created_at expires_in refresh_token token_type], tokens.keys.sort
    assert_signed_out other_phone
    assert_signed_out @headers
    get api_v1_current_user_url, headers: { "X-Api-Key" => api_key.plain_key }
    assert_response :success
    get api_v1_current_user_url, headers: bearer(tokens["access_token"])
    assert_response :success
  end

  test "the new sign-in belongs to the same phone and can be refreshed" do
    device = @user.mobile_devices.first

    change_password
    post "/api/v1/auth/refresh", params: { refresh_token: response.parsed_body["refresh_token"], device: { device_id: device.device_id } }, as: :json

    assert_response :success
    assert_equal device.id, Doorkeeper::AccessToken.by_token(response.parsed_body["access_token"]).mobile_device_id
  end

  test "refuses what the web refuses and changes nothing" do
    web_session = @user.sessions.create!

    [ { current_password: "wrong" }, { current_password: nil }, { current_password: "" }, { password: "" }, { password: nil },
      { password: "short", password_confirmation: "short" }, { password_confirmation: "different" }, { password_confirmation: nil } ].each do |params|
      assert_no_changes -> { [ @user.reload.password_digest, SecurityAuditLog.count ] }, params.inspect do
        change_password(**params)
      end
      assert_api_error :unprocessable_entity, "validation_failed"
    end

    assert Session.exists?(web_session.id)
    get api_v1_current_user_url, headers: @headers
    assert_response :success
  end

  test "is refused where only SSO signs in" do
    AuthConfig.stubs(:local_login_enabled?).returns(false)

    assert_no_changes(-> { @user.reload.password_digest }) { change_password }

    assert_api_error :forbidden, "password_managed_elsewhere"
  end

  test "a user without a password cannot set one" do
    user = users(:sso_only)
    @headers = sign_in_app(user)

    [ "", nil, NEW_PASSWORD ].each do |current_password|
      change_password(current_password: current_password)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
    assert_nil user.reload.password_digest
  end

  test "works for guests" do
    @headers = sign_in_app(users(:intro_user))

    change_password

    assert_response :success
  end

  test "keeps passwords and tokens out of the log" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(logger)
    change_password
    Rails.logger.stop_broadcasting_to(logger)

    assert_response :success
    assert_includes log.string, "\"current_password\" => \"[FILTERED]\""
    [ NEW_PASSWORD, user_password_test, *response.parsed_body.values_at("access_token", "refresh_token") ].each do |secret|
      assert_not_includes log.string, secret
    end
  end

  test "is only for the mobile app" do
    assert_no_changes -> { @user.reload.password_digest } do
      assert_only_for_mobile_app(@user) do |headers|
        @headers = headers
        change_password
      end
    end
  end

  private

    def change_password(**params)
      body = { current_password: user_password_test, password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD, **params }
      patch api_v1_current_user_password_url, params: body, headers: @headers, as: :json
    end

    def assert_signed_out(headers)
      get api_v1_current_user_url, headers: headers
      assert_response :unauthorized
    end
end
