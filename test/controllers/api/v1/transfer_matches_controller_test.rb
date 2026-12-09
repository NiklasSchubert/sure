# frozen_string_literal: true

require "test_helper"

class Api::V1::TransferMatchesControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @depository = accounts(:depository)
    @credit_card = accounts(:credit_card)

    @outflow = create_transaction(account: @depository, amount: 431.17, name: "Card payment", date: Date.current)
    @inflow = create_transaction(account: @credit_card, amount: -431.17, name: "Payment received", date: 1.day.ago.to_date)

    @user.api_keys.active.destroy_all
    @api_key = ApiKey.create!(
      user: @user,
      name: "Test Read-Write Key",
      scopes: [ "read_write" ],
      display_key: "test_rw_#{SecureRandom.hex(8)}"
    )
    @read_only_api_key = ApiKey.create!(
      user: @user,
      name: "Test Read-Only Key",
      scopes: [ "read" ],
      display_key: "test_ro_#{SecureRandom.hex(8)}",
      source: "mobile"
    )

    Redis.new.del("api_rate_limit:#{@api_key.id}")
    Redis.new.del("api_rate_limit:#{@read_only_api_key.id}")
  end

  # SHOW

  test "lists the opposite transactions and the accounts to match with" do
    get api_v1_transaction_transfer_match_url(@outflow.transaction), headers: api_headers(@read_only_api_key)
    assert_response :success

    body = JSON.parse(response.body)
    candidate = body["candidates"].find { |row| row.dig("transaction", "id") == @inflow.entryable_id }
    assert_not_nil candidate
    assert_equal "Payment received", candidate.dig("transaction", "name")
    assert_equal @credit_card.id, candidate.dig("transaction", "account", "id")
    assert_equal 1, candidate["days_apart"]
    assert_equal false, candidate["previously_rejected"]

    account_ids = body["accounts"].map { |account| account["id"] }
    assert_includes account_ids, @credit_card.id
    assert_not_includes account_ids, @depository.id, "the transaction's own account is no target"
  end

  # CREATE

  test "matches a transaction with an opposite one" do
    post api_v1_transaction_transfer_match_url(@outflow.transaction),
         params: { transfer_match: { counterpart_transaction_id: @inflow.entryable_id } },
         headers: api_headers(@api_key), as: :json
    assert_response :created

    body = JSON.parse(response.body)
    assert_equal @outflow.entryable_id, body["id"]
    assert_equal "confirmed", body.dig("transfer", "status")

    transfer = @outflow.transaction.reload.transfer
    assert_equal @inflow.entryable_id, transfer.inflow_transaction_id
    assert transfer.confirmed?
  end

  test "books the missing side in a target account" do
    assert_difference -> { @credit_card.entries.count } => 1 do
      post api_v1_transaction_transfer_match_url(@outflow.transaction),
           params: { transfer_match: { target_account_id: @credit_card.id } },
           headers: api_headers(@api_key), as: :json
    end
    assert_response :created

    transfer = @outflow.transaction.reload.transfer
    assert transfer.confirmed?
    assert_equal @credit_card.id, transfer.inflow_transaction.entry.account_id
    assert_equal(-@outflow.amount, transfer.inflow_transaction.entry.amount)
  end

  test "returns 422 unless exactly one of counterpart or account is given" do
    [ {}, { counterpart_transaction_id: @inflow.entryable_id, target_account_id: @credit_card.id } ].each do |match|
      post api_v1_transaction_transfer_match_url(@outflow.transaction),
           params: { transfer_match: match }, headers: api_headers(@api_key), as: :json
      assert_response :unprocessable_entity
    end
    assert_nil @outflow.transaction.reload.transfer
  end

  test "returns 422 when the pair cannot form a transfer" do
    other = create_transaction(account: @credit_card, amount: -12.5, name: "Unrelated", date: Date.current)

    post api_v1_transaction_transfer_match_url(@outflow.transaction),
         params: { transfer_match: { counterpart_transaction_id: other.entryable_id } },
         headers: api_headers(@api_key), as: :json
    assert_response :unprocessable_entity
    assert_equal "validation_failed", JSON.parse(response.body)["error"]
    assert_nil @outflow.transaction.reload.transfer
  end

  test "returns 404 for an unknown counterpart or account" do
    [ { counterpart_transaction_id: SecureRandom.uuid }, { target_account_id: "not-a-uuid" } ].each do |match|
      post api_v1_transaction_transfer_match_url(@outflow.transaction),
           params: { transfer_match: match }, headers: api_headers(@api_key), as: :json
      assert_response :not_found
    end
  end

  # DESTROY

  test "not a transfer: the hint goes and is not offered again" do
    delete api_v1_transaction_transfer_match_url(@outflow.transaction), headers: api_headers(@api_key)
    assert_response :success
    assert_equal false, JSON.parse(response.body)["transfer_hint"]

    assert RejectedTransfer.exists?(inflow_transaction_id: @inflow.entryable_id, outflow_transaction_id: @outflow.entryable_id)

    get api_v1_transaction_url(@inflow.transaction), headers: api_headers(@api_key)
    assert_equal false, JSON.parse(response.body)["transfer_hint"]
  end

  # AUTH

  test "a read-only key can list but not match or dismiss" do
    post api_v1_transaction_transfer_match_url(@outflow.transaction),
         params: { transfer_match: { counterpart_transaction_id: @inflow.entryable_id } },
         headers: api_headers(@read_only_api_key), as: :json
    assert_response :forbidden

    delete api_v1_transaction_transfer_match_url(@outflow.transaction), headers: api_headers(@read_only_api_key)
    assert_response :forbidden

    assert_nil @outflow.transaction.reload.transfer
    assert_not RejectedTransfer.exists?(outflow_transaction_id: @outflow.entryable_id)
  end

  test "a read-only share cannot match, even with a read_write key" do
    viewer = User.create!(family: @family, email: "viewer-#{SecureRandom.hex(4)}@example.com",
                          password: "password123", password_confirmation: "password123", role: "member")
    @depository.update!(owner: @user)
    AccountShare.create!(account: @depository, user: viewer, permission: "read_only")
    key = ApiKey.create!(user: viewer, name: "Viewer RW", scopes: [ "read_write" ],
                         display_key: "test_v_#{SecureRandom.hex(8)}")
    Redis.new.del("api_rate_limit:#{key.id}")

    post api_v1_transaction_transfer_match_url(@outflow.transaction),
         params: { transfer_match: { target_account_id: @credit_card.id } },
         headers: api_headers(key), as: :json
    assert_response :forbidden
    assert_nil @outflow.transaction.reload.transfer
  end

  test "returns 401 without an API key" do
    get api_v1_transaction_transfer_match_url(@outflow.transaction)
    assert_response :unauthorized
  end

  test "returns 404 for an unknown transaction" do
    get api_v1_transaction_transfer_match_url(SecureRandom.uuid), headers: api_headers(@api_key)
    assert_response :not_found
  end
end
