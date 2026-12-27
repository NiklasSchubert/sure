# frozen_string_literal: true

require "test_helper"

class Api::V1::InviteCodesControllerTest < ActionDispatch::IntegrationTest
  include SettingsApiTestHelper

  setup do
    self_host
    InviteCode.delete_all
  end

  test "creates, lists and deletes codes" do
    post "/api/v1/invite_codes", headers: app_headers(@super_admin), as: :json
    assert_response :created
    code = InviteCode.sole
    assert_equal [ code.id, code.token ], response.parsed_body.values_at("id", "token")

    get "/api/v1/invite_codes", headers: app_headers(@super_admin)
    assert_equal [ code.token ], response.parsed_body["invite_codes"].pluck("token")

    delete "/api/v1/invite_codes/#{code.id}", headers: app_headers(@super_admin), as: :json
    assert_response :no_content
    assert_empty InviteCode.all

    delete "/api/v1/invite_codes/#{code.id}", headers: app_headers(@super_admin), as: :json
    assert_api_error :not_found, "record_not_found"
  end

  test "is for super admins in the mobile app of a self-hosted server" do
    code = InviteCode.create!

    [ @admin, @member, @guest ].each { |user| assert_refused code, app_headers(user), "forbidden" }
    assert_refused code, key_headers(@super_admin), "app_sign_in_required"
    assert_refused code, other_client_headers(@super_admin), "app_sign_in_required"

    Rails.configuration.stubs(:app_mode).returns("managed".inquiry)
    assert_refused code, app_headers(@super_admin), "feature_disabled"
  end

  private

    def assert_refused(code, headers, error)
      assert_no_changes -> { InviteCode.pluck(:id) } do
        get "/api/v1/invite_codes", headers: headers
        assert_api_error :forbidden, error
        post "/api/v1/invite_codes", headers: headers, as: :json
        assert_api_error :forbidden, error
        delete "/api/v1/invite_codes/#{code.id}", headers: headers, as: :json
        assert_api_error :forbidden, error
      end
    end
end
