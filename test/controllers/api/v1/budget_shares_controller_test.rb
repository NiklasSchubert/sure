# frozen_string_literal: true

require "test_helper"

class Api::V1::BudgetSharesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @user = users(:josh)
    @viewer = users(:ann)
    @user.family.update!(personal_budgets: true)
    @user.update_preview_features_enabled(true)
    @key = create_api_key(@user)
  end

  test "lists the other active members with what they may do" do
    @user.share_budget_with(@viewer, permission: "read_only")
    users(:new_email).update_columns(active: false)

    get api_v1_budget_shares_url, headers: api_headers(@key)

    assert_response :success
    shares = response.parsed_body["budget_shares"]
    assert_includes shares, { "id" => @viewer.id, "name" => "Ann Tester", "permission" => "read_only" }
    assert_includes shares, { "id" => users(:empty).id, "name" => "User One", "permission" => nil }
    ids = shares.pluck("id")
    assert_not_includes ids, @user.id
    assert_not_includes ids, users(:new_email).id
    assert_not_includes ids, users(:family_admin).id
  end

  test "gives, changes and takes access, for a guest as well" do
    [ @user, users(:intro_user) ].each do |owner|
      owner.update_preview_features_enabled(true)
      @key = create_api_key(owner)

      %w[read_only read_write].each do |permission|
        share @viewer, permission
        assert_response :success
        assert_equal permission, response.parsed_body["permission"]
        assert_equal permission, owner.budget_shares_given.find_by(viewer: @viewer).permission
      end

      share @viewer, nil
      assert_response :success
      assert_not owner.budget_shares_given.exists?(viewer: @viewer)
    end
  end

  test "refuses other permissions and other people" do
    share @viewer, "owner"
    assert_api_error :unprocessable_entity, "validation_failed"

    patch api_v1_budget_share_url(@viewer), headers: api_headers(@key), as: :json
    assert_api_error :unprocessable_entity, "validation_failed"

    [ users(:family_admin), @user ].each do |other|
      share other, "read_only"
      assert_response :not_found
    end
    patch api_v1_budget_share_url("nobody"), params: { permission: "read_only" }, headers: api_headers(@key), as: :json
    assert_response :not_found
    assert_empty @user.budget_shares_given
  end

  test "is offered when the web offers it" do
    @user.family.update!(personal_budgets: false)
    share @viewer, "read_only"
    assert_api_error :forbidden, "personal_budgets_disabled"

    @user.update_preview_features_enabled(false)
    get api_v1_budget_shares_url, headers: api_headers(@key)
    assert_api_error :forbidden, "feature_disabled"
  end

  test "needs a key, and the write scope for changes" do
    get api_v1_budget_shares_url
    assert_response :unauthorized

    @key = create_api_key(@user, "read")
    share @viewer, "read_only"
    assert_api_error :forbidden, "insufficient_scope"
  end

  private

    def share(viewer, permission)
      patch api_v1_budget_share_url(viewer), params: { permission: permission }, headers: api_headers(@key), as: :json
    end

    def api_headers(key)
      { "X-Api-Key" => key.plain_key }
    end
end
