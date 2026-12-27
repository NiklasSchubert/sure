# frozen_string_literal: true

require "test_helper"

class Api::V1::EmailChangesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper, ActionMailer::TestHelper

  setup do
    MobileDevice.instance_variable_set(:@shared_oauth_application, nil)
    @user = users(:family_member)
    @headers = bearer(MobileDevice.shared_oauth_application)
  end

  teardown { MobileDevice.instance_variable_set(:@shared_oauth_application, nil) }

  test "waits for the confirmation of the new address" do
    Setting.stubs(:require_email_confirmation).returns(true)

    assert_enqueued_emails(1) { change_to " New@Example.com " }

    assert_response :success
    assert_equal [ "jakobdylan@yahoo.com", "new@example.com" ], response.parsed_body.values_at("email", "unconfirmed_email")

    assert_enqueued_emails(1) { resend_confirmation }
    assert_response :success
  end

  test "changes the address at once where the server asks for no confirmation" do
    Rails.configuration.stubs(:app_mode).returns("self_hosted".inquiry)
    Setting.stubs(:require_email_confirmation).returns(false)

    assert_no_enqueued_emails { change_to "new@example.com" }

    assert_response :success
    assert_equal [ "new@example.com", nil ], response.parsed_body.values_at("email", "unconfirmed_email")

    change_to users(:family_admin).email
    assert_api_error :unprocessable_entity, "validation_failed"
    assert_equal "new@example.com", @user.reload.email
  end

  test "refuses what is no new address" do
    [ "", "nobody", "a b@example.com", @user.email, { a: 1 } ].each do |email|
      assert_no_enqueued_emails { change_to email }
      assert_api_error :unprocessable_entity, "validation_failed"
    end
    assert_nil @user.reload.unconfirmed_email
  end

  test "has nothing to send again without a pending change" do
    assert_no_enqueued_emails { resend_confirmation }

    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "saves no session and counts as no sign-in" do
    Setting.stubs(:require_email_confirmation).returns(true)
    @user.update_columns(last_login_at: 3.days.ago)

    assert_no_changes -> { [ Session.count, @user.reload.last_login_at ] } do
      change_to "new@example.com"
      assert_response :success
      resend_confirmation
      assert_response :success
    end
  end

  test "refuses API keys and other OAuth clients" do
    impostor = Doorkeeper::Application.create!(
      name: "Other client", redirect_uri: "https://example.com/callback", scopes: "read_write", confidential: false
    )
    @user.update!(unconfirmed_email: "pending@example.com")

    [ { "X-Api-Key" => create_api_key(@user).plain_key }, bearer(impostor) ].each do |headers|
      @headers = headers
      assert_no_enqueued_emails do
        change_to "new@example.com"
        assert_api_error :forbidden, "app_sign_in_required"
        resend_confirmation
        assert_api_error :forbidden, "app_sign_in_required"
      end
    end
    assert_equal [ "jakobdylan@yahoo.com", "pending@example.com" ], [ @user.reload.email, @user.unconfirmed_email ]
  end

  test "needs the write scope" do
    post api_v1_current_user_email_change_url, params: { email: "new@example.com" }, as: :json
    assert_response :unauthorized

    @headers = bearer(MobileDevice.shared_oauth_application, scopes: "read")
    change_to "new@example.com"
    assert_api_error :forbidden, "insufficient_scope"
    resend_confirmation
    assert_api_error :forbidden, "insufficient_scope"
  end

  private

    def change_to(email)
      post api_v1_current_user_email_change_url, params: { email: email }, headers: @headers, as: :json
    end

    def resend_confirmation
      post resend_api_v1_current_user_email_change_url, headers: @headers
    end

    def bearer(application, scopes: "read_write")
      token = Doorkeeper::AccessToken.create!(application: application, resource_owner_id: @user.id, scopes: scopes)
      { "Authorization" => "Bearer #{token.plaintext_token}" }
    end
end
