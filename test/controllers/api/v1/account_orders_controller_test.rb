# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountOrdersControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @user = users(:family_admin)
    @api_key = create_api_key(@user)
    @ids = [ accounts(:connected).id, accounts(:depository).id ]
  end

  test "saves the order of a type and switches to it" do
    get "/api/v1/account_order", headers: api_headers(@api_key)
    assert_equal({ "manual" => false, "account_ids" => {} }, JSON.parse(response.body))

    save_order(account_type: "depository", account_ids: @ids)

    assert_response :success
    assert_equal({ "manual" => true, "account_ids" => { "depository" => @ids } }, JSON.parse(response.body))
    assert @user.reload.account_order.manual?
  end

  test "leaves out accounts the user cannot see" do
    accounts(:connected).account_shares.destroy_all
    accounts(:depository).account_shares.destroy_all
    accounts(:depository).share_with!(users(:family_member))

    save_order(account_type: "depository", account_ids: @ids, key: create_api_key(users(:family_member)))
    assert_equal [ accounts(:depository).id ], JSON.parse(response.body).dig("account_ids", "depository")
  end

  test "refuses an unknown type or no list, and keeps the setting" do
    [ { account_type: "piggy_bank", account_ids: @ids }, { account_type: "depository", account_ids: nil } ].each do |invalid|
      save_order(**invalid)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
    assert_not @user.reload.account_order.manual?
  end

  test "a read-only key reads but does not write" do
    key = create_api_key(@user, "read", source: "mobile")
    get "/api/v1/account_order", headers: api_headers(key)
    assert_response :success
    save_order(account_type: "depository", account_ids: @ids, key: key)
    assert_api_error :forbidden, "insufficient_scope"
  end

  test "requires authentication" do
    get "/api/v1/account_order"
    assert_response :unauthorized
  end

  private

    def save_order(key: @api_key, **params)
      patch "/api/v1/account_order", params: params, headers: api_headers(key), as: :json
    end
end
