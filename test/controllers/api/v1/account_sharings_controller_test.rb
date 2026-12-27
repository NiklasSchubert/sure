# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountSharingsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @owner = users(:family_admin)
    @member = users(:family_member)
    @account = accounts(:depository)
    @account.account_shares.destroy_all
    @api_key = create_api_key(@owner)
  end

  test "the owner shares, changes the permission and stops sharing" do
    share(shared: true, permission: "read_write")
    assert_response :success
    assert_equal "read_write", @account.permission_for(@member).to_s
    assert_equal({ "user_id" => @member.id, "name" => @member.display_name, "shared" => true, "permission" => "read_write" }, shown_member)

    share(shared: true, permission: "full_control")
    assert_equal "full_control", shown_member["permission"]

    share(shared: false)
    assert_equal false, shown_member["shared"]
    assert_nil @account.permission_for(@member)
  end

  test "members who are not listed keep their share" do
    @account.share_with!(@member, permission: "read_only")
    patch_sharing({ members: [] })
    assert_response :success
    assert_equal :read_only, @account.permission_for(@member)
  end

  test "never shares with another family" do
    assert_no_difference("AccountShare.count") do
      patch_sharing({ members: [ { user_id: users(:empty).id, shared: true, permission: "full_control" } ] })
    end
  end

  test "refuses unknown permissions and missing choices" do
    [ { shared: true, permission: "admin" }, { permission: "read_only" } ].each do |invalid|
      share(**invalid)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
    patch_sharing({})
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "nobody but the owner manages members or sees them" do
    AccountShare::PERMISSIONS.each do |permission|
      key = key_for_share(@account, permission)
      get_sharing(key: key)
      assert_response :success
      assert_equal [ false, [], permission ], JSON.parse(response.body).values_at("can_manage", "members", "permission")

      share(shared: true, permission: "full_control", key: key)
      assert_api_error :forbidden, "forbidden"
      assert_equal permission, @account.permission_for(@member).to_s
    end
  end

  test "a member decides whether the account counts in their finances" do
    key = key_for_share(@account, "read_only")

    set_inclusion(false, key: key)
    assert_response :success
    assert_equal false, JSON.parse(response.body)["include_in_finances"]
    assert_not @account.account_shares.find_by(user: @member).include_in_finances?

    set_inclusion(nil, key: key)
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "the owner's own account always counts" do
    set_inclusion(false)
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "a read-only key and another family change nothing" do
    share(shared: true, key: create_api_key(@owner, "read", source: "mobile"))
    assert_api_error :forbidden, "insufficient_scope"
    share(shared: true, key: create_api_key(users(:empty)))
    assert_api_error :not_found, "not_found"
  end

  test "requires authentication" do
    get "/api/v1/accounts/#{@account.id}/sharing"
    assert_response :unauthorized
  end

  private

    def share(key: @api_key, **settings)
      patch_sharing({ members: [ { user_id: @member.id, **settings } ] }, key: key)
    end

    def shown_member
      JSON.parse(response.body)["members"].find { |member| member["user_id"] == @member.id }
    end

    def patch_sharing(params, key: @api_key)
      patch "/api/v1/accounts/#{@account.id}/sharing", params: params, headers: api_headers(key), as: :json
    end

    def set_inclusion(is_included, key: @api_key)
      patch "/api/v1/accounts/#{@account.id}/sharing/finance_inclusion",
            params: { include_in_finances: is_included }, headers: api_headers(key), as: :json
    end

    def get_sharing(key: @api_key)
      get "/api/v1/accounts/#{@account.id}/sharing", headers: api_headers(key)
    end
end
