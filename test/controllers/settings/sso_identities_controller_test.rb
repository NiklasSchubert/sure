require "test_helper"

class Settings::SsoIdentitiesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in @user = users(:family_admin) }

  test "disconnects an identity and records it" do
    assert_difference -> { @user.oidc_identities.count } => -1, -> { SsoAuditLog.by_event("unlink").for_user(@user).count } => 1 do
      delete settings_sso_identity_path(oidc_identities(:bob_google))
    end

    assert_redirected_to settings_security_path
    assert_equal I18n.t("settings.sso_identities.destroy.success", provider: "openid_connect"), flash[:notice]
  end

  test "keeps the last identity of a user without a password" do
    @user.update_columns(password_digest: nil)

    assert_no_difference [ "OidcIdentity.count", "SsoAuditLog.count" ] do
      delete settings_sso_identity_path(oidc_identities(:bob_google))
    end

    assert_redirected_to settings_security_path
    assert_equal I18n.t("settings.sso_identities.destroy.cannot_unlink_last"), flash[:alert]
  end

  test "disconnects one of several identities of a user without a password" do
    @user.update_columns(password_digest: nil)
    @user.oidc_identities.create!(provider: "github", uid: "bob")

    assert_difference -> { @user.oidc_identities.count }, -1 do
      delete settings_sso_identity_path(oidc_identities(:bob_google))
    end
  end

  test "leaves the identities of others alone" do
    assert_no_difference "OidcIdentity.count" do
      delete settings_sso_identity_path(oidc_identities(:jakob_google))
    end

    assert_response :not_found
  end
end
