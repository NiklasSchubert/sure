require "test_helper"

# The web and the app each load the user before they lock it, so @web and @app
# hold what was true before the other one was done.
class User::AccountSecurityTest < ActiveSupport::TestCase
  include SqlQueryCapture

  setup do
    @user = users(:family_member)
    @user.setup_mfa!
    @web = User.find(@user.id)
    @app = User.find(@user.id)
  end

  test "a wrong code on the web leaves what the app confirmed meanwhile" do
    assert_equal :invalid_code, refusal_of { confirm(@web, code: "wrong") }
    codes = confirm(@app)
    @web.discard_mfa_setup!

    assert_enabled_with codes
  end

  test "a secret discarded meanwhile cannot be confirmed" do
    code = current_code
    @web.discard_mfa_setup!

    assert_equal :invalid_code, refusal_of { confirm(@app, code: code) }
    assert_off
  end

  test "a second confirmation keeps the backup codes of the first" do
    codes = confirm(@app)

    assert_no_difference "SecurityAuditLog.count" do
      assert_equal :already_enabled, refusal_of { confirm(@web, code: codes.last) }
    end
    assert_enabled_with codes
  end

  test "turning off undoes a confirmation it did not know of" do
    confirm(@app)

    assert turn_off(@web)
    assert_off
  end

  test "a confirmation does not bring back what was turned off meanwhile" do
    code = current_code
    assert turn_off(@web)

    assert_equal :invalid_code, refusal_of { confirm(@app, code: code) }
    assert_off
  end

  test "preparing keeps a second factor that is on, and a secret that is pending" do
    @user.disable_mfa!
    @web = User.find(@user.id)
    @app = User.find(@user.id)
    assert @app.prepare_mfa_setup!
    secret = @app.otp_secret
    assert @web.prepare_mfa_setup!
    assert_equal secret, @web.otp_secret

    @user.reload
    codes = confirm(@app)
    assert_not @web.prepare_mfa_setup!
    assert_enabled_with codes
  end

  test "each step locks the user" do
    code = current_code
    { prepare: -> { @app.prepare_mfa_setup! }, discard: -> { @web.discard_mfa_setup! },
      confirm: -> { refusal_of { confirm(@app, code: code) } }, turn_off: -> { turn_off(@web) } }.each do |name, step|
      queries = capture_sql_queries(&step)
      assert queries.any? { |query| query.match?(/FROM "users".*FOR UPDATE/) }, name.to_s
    end
  end

  private

    def current_code
      ROTP::TOTP.new(@user.otp_secret).now
    end

    def confirm(user, code: current_code)
      user.confirm_mfa_setup!(password: user_password_test, code: code, request: ActionDispatch::TestRequest.create)
    end

    def turn_off(user)
      user.turn_off_mfa(password: user_password_test, request: ActionDispatch::TestRequest.create)
    end

    def refusal_of(&block)
      assert_raises(User::MfaSetupRefused, &block).reason
    end

    def assert_enabled_with(codes)
      user = User.find(@user.id)
      assert user.otp_required?
      assert user.otp_secret.present?, "on without a secret locks the user out"
      assert user.verify_otp?(codes.first), "the codes shown first must stay valid"
    end

    def assert_off
      user = User.find(@user.id)
      assert_not user.otp_required?
      assert_nil user.otp_secret
    end
end
