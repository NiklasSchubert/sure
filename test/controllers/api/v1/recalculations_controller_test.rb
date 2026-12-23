# frozen_string_literal: true

require "test_helper"

class Api::V1::RecalculationsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @account = accounts(:depository)
    @account.syncs.destroy_all
    @api_key = create_api_key(users(:family_admin))
    @read_only_api_key = create_api_key(users(:family_admin), "read", source: "mobile")
  end

  test "shows the account's latest one" do
    get_recalculation
    assert_response :success
    assert_equal({ "id" => nil, "status" => nil, "in_progress" => false }, JSON.parse(response.body))

    @account.syncs.create!(status: "failed", created_at: 1.hour.ago)
    latest = @account.syncs.create!(status: "syncing")
    get_recalculation
    assert_equal({ "id" => latest.id, "status" => "syncing", "in_progress" => true }, JSON.parse(response.body))

    latest.update!(status: "completed")
    get_recalculation
    assert_equal({ "id" => latest.id, "status" => "completed", "in_progress" => false }, JSON.parse(response.body))
  end

  test "starts one, or answers with the one in progress" do
    assert_enqueued_with(job: SyncJob) { start_recalculation }
    assert_response :accepted
    first = JSON.parse(response.body)
    assert_equal "pending", first["status"]

    assert_no_difference("Sync.count") { start_recalculation }
    assert_equal first["id"], JSON.parse(response.body)["id"]
  end

  test "a share that cannot write only looks" do
    key = key_for_share(@account, "read_write")

    get_recalculation(key: key)
    assert_response :success

    assert_no_difference("Sync.count") { start_recalculation(key: key) }
    assert_api_error :forbidden, "forbidden"
  end

  test "a read-only key cannot start one" do
    start_recalculation(key: @read_only_api_key)
    assert_api_error :forbidden, "insufficient_scope"
  end

  test "another family's account is not found" do
    key = create_api_key(users(:empty))

    get_recalculation(key: key)
    assert_api_error :not_found, "not_found"
    assert_no_difference("Sync.count") { start_recalculation(key: key) }
    assert_api_error :not_found, "not_found"
  end

  test "requires authentication" do
    get "/api/v1/accounts/#{@account.id}/recalculation"
    assert_response :unauthorized
  end

  private

    def get_recalculation(key: @read_only_api_key)
      get "/api/v1/accounts/#{@account.id}/recalculation", headers: api_headers(key)
    end

    def start_recalculation(key: @api_key)
      post "/api/v1/accounts/#{@account.id}/recalculation", headers: api_headers(key)
    end
end
