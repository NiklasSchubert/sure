# frozen_string_literal: true

require "test_helper"

class Api::V1::UserTwoFactorControllerTest < ActionDispatch::IntegrationTest
  include MobileAppTestHelper

  setup do
    @user = users(:family_member)
    @headers = sign_in_app(@user)
  end

  test "turns on with a code from the secret and the password" do
    send_to :setup
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    secret, url = response.parsed_body.values_at("secret", "otpauth_url")
    assert_equal @user.reload.otp_secret, secret
    assert_equal @user.provisioning_uri, url
    assert_not @user.otp_required?, "an unconfirmed secret must not lock anyone out"

    confirm code: ROTP::TOTP.new(secret).now
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    codes = response.parsed_body["backup_codes"]
    assert_equal User::MFA_BACKUP_CODE_COUNT, codes.uniq.length
    assert @user.reload.otp_required?
    assert @user.verify_otp?(codes.first)
    assert SecurityAuditLog.exists?(user: @user, event_type: "mfa_enabled")
  end

  test "keeps the secret until it is confirmed" do
    2.times { send_to :setup }

    assert_equal 1, [ response.parsed_body["secret"], @user.reload.otp_secret ].uniq.length
  end

  test "a wrong code or password leaves the setup pending" do
    send_to :setup
    secret = @user.reload.otp_secret

    [ [ { code: "000000x" }, "invalid_code" ], [ { code: nil }, "invalid_code" ],
      [ { password: "wrong" }, "invalid_password" ], [ { password: nil }, "invalid_password" ] ].each do |params, error|
      confirm code: ROTP::TOTP.new(secret).now, **params
      assert_api_error :unprocessable_entity, error
      assert_not @user.reload.otp_required?
      assert_equal secret, @user.otp_secret
    end
  end

  test "a code that was used already is told apart" do
    @user.setup_mfa!
    code = ROTP::TOTP.new(@user.otp_secret).now
    assert @user.verify_otp?(code)

    confirm code: code

    assert_api_error :unprocessable_entity, "code_already_used"
  end

  test "never touches what is on already" do
    turn_on

    assert_no_changes -> { @user.reload.attributes.slice("otp_secret", "otp_required", "otp_backup_codes") } do
      send_to :setup
      assert_api_error :conflict, "already_enabled"
      confirm code: ROTP::TOTP.new(@user.otp_secret).now
      assert_api_error :conflict, "already_enabled"
    end
  end

  test "says in the language of the app that it is on already" do
    turn_on
    @headers = @headers.merge("Accept-Language" => "de")

    send_to :setup

    assert_equal "Die Zwei-Faktor-Authentifizierung ist bereits aktiv.", response.parsed_body["message"]
  end

  test "turns off with the password only" do
    turn_on
    @user.webauthn_credentials.create!(nickname: "Key", credential_id: "key", public_key: "public-key")

    [ "wrong", "", nil ].each do |password|
      send_to :disable, password: password
      assert_api_error :unprocessable_entity, "invalid_password"
      assert @user.reload.otp_required?
    end

    send_to :disable, password: user_password_test
    assert_response :no_content
    assert_not @user.reload.otp_required?
    assert_nil @user.otp_secret
    assert_empty @user.webauthn_credentials
    assert SecurityAuditLog.exists?(user: @user, event_type: "mfa_disabled")
  end

  test "is closed to users without a password" do
    @headers = sign_in_app(users(:sso_only))

    %i[setup confirm disable].each do |action|
      send_to action
      assert_api_error :forbidden, "local_password_required"
    end
    assert_nil users(:sso_only).reload.otp_secret
  end

  test "the shared demo family cannot turn it on" do
    host! "demo.sure.am"
    @user.family.subscription.update!(stripe_id: Subscription::DEMO_STRIPE_ID)

    %i[setup confirm].each do |action|
      send_to action
      assert_api_error :forbidden, "demo_family_restricted"
    end
    assert_nil @user.reload.otp_secret

    get api_v1_current_user_security_url, headers: @headers
    assert_equal false, response.parsed_body["two_factor_available"]
  end

  test "works for guests" do
    @headers = sign_in_app(users(:intro_user))

    send_to :setup

    assert_response :success
  end

  test "is only for the mobile app" do
    turn_on

    %i[setup confirm disable].each do |action|
      assert_only_for_mobile_app(@user) do |headers|
        @headers = headers
        send_to action, password: user_password_test
      end
    end
    assert @user.reload.otp_required?
  end

  private

    def turn_on
      @user.setup_mfa!
      @user.enable_mfa!
    end

    def confirm(**params)
      send_to :confirm, password: user_password_test, **params
    end

    def send_to(action, **params)
      post "/api/v1/users/me/two_factor/#{action}", params: params, headers: @headers, as: :json
    end
end
