# frozen_string_literal: true

require "test_helper"

class Api::V1::TransactionDetailsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper, ActiveJob::TestHelper, EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @account = accounts(:investment)
    @entry = create_transaction(account: @account, amount: 120)
    @key = create_api_key(@user)
  end

  test "shows and lifts the protection from bank syncs" do
    @entry.update!(user_modified: true, import_locked: true, locked_attributes: { "name" => Time.current })
    @entry.transaction.update!(locked_attributes: { "category_id" => Time.current })

    fetch_details
    assert_equal true, response.parsed_body["protected_from_sync"]
    assert_equal %w[category_id name], response.parsed_body["locked_fields"].sort

    unlock

    assert_response :success
    assert_equal false, response.parsed_body["protected_from_sync"]
    assert_empty response.parsed_body["locked_fields"]
    assert_not @entry.reload.protected_from_sync?
    assert_empty @entry.transaction.locked_attributes
  end

  test "says nothing about the protection of an excluded transaction, as the web does" do
    @entry.update!(excluded: true, user_modified: true)

    fetch_details

    assert_equal false, response.parsed_body["protected_from_sync"]
  end

  test "sets and clears the activity, and protects it from the next sync" do
    assert_enqueued_with(job: SyncJob) { choose_activity "Dividend" }

    assert_response :success
    assert_equal [ "Dividend", true ], response.parsed_body.values_at("investment_activity_label", "protected_from_sync")
    assert @entry.reload.transaction.locked?(:investment_activity_label)

    choose_activity nil
    assert_response :success
    assert_nil @entry.reload.transaction.investment_activity_label
  end

  test "refuses an unknown activity, none at all and an account without activities" do
    choose_activity "Lottery"
    assert_api_error :unprocessable_entity, "validation_failed"

    patch api_v1_transaction_details_url(@entry.entryable_id), params: {}, headers: api_headers(@key), as: :json
    assert_api_error :unprocessable_entity, "validation_failed"

    @entry = create_transaction(account: accounts(:depository))
    fetch_details
    assert_equal false, response.parsed_body["takes_activity_label"]
    choose_activity "Dividend"
    assert_api_error :unprocessable_entity, "validation_failed"
    assert_nil @entry.reload.transaction.investment_activity_label
  end

  test "changes need full access to the account" do
    @entry.update!(user_modified: true)

    %w[read_only read_write].each do |permission|
      @key = key_for_share(@account, permission)
      fetch_details
      assert_equal false, response.parsed_body["can_update"], permission
      unlock
      assert_api_error :forbidden, "forbidden"
      choose_activity "Fee"
      assert_api_error :forbidden, "forbidden"
    end
    assert @entry.reload.user_modified?

    @key = key_for_share(@account, "full_control")
    fetch_details
    assert_equal true, response.parsed_body["can_update"]
    unlock
    assert_response :success
  end

  test "a transaction the user cannot see is not found" do
    @account.account_shares.destroy_all
    @key = create_api_key(users(:family_member))

    fetch_details
    assert_api_error :not_found, "not_found"
    unlock
    assert_api_error :not_found, "not_found"
  end

  test "needs a key, and the write scope to change anything" do
    get api_v1_transaction_details_url(@entry.entryable_id)
    assert_response :unauthorized

    @key = create_api_key(@user, "read")
    fetch_details
    assert_response :success
    unlock
    assert_api_error :forbidden, "insufficient_scope"
    choose_activity "Fee"
    assert_api_error :forbidden, "insufficient_scope"
  end

  private

    def fetch_details
      get api_v1_transaction_details_url(@entry.entryable_id), headers: api_headers(@key)
    end

    def unlock
      post unlock_api_v1_transaction_details_url(@entry.entryable_id), headers: api_headers(@key)
    end

    def choose_activity(label)
      patch api_v1_transaction_details_url(@entry.entryable_id), params: { investment_activity_label: label },
                                                                 headers: api_headers(@key), as: :json
    end
end
