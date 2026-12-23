# frozen_string_literal: true

require "test_helper"

class Api::V1::TransferChangesControllerTest < ActionDispatch::IntegrationTest
  include TransferApiTestHelper

  setup do
    set_up_transfer_api
  end

  test "destroy requires authentication" do
    delete api_v1_transfer_url(book_transfer)

    assert_response :unauthorized
  end

  test "destroy keeps both transactions as ordinary ones and deletes the fees" do
    transfer = book_transfer(source_fee_amount: "1.5")
    legs = [ transfer.outflow_transaction, transfer.inflow_transaction ]
    fee = transfer.fee_transactions.sole
    Sync.where(syncable: [ @checking, @savings ]).delete_all

    remove(transfer)

    assert_response :success
    assert_not Transfer.exists?(transfer.id)
    assert_not Transaction.exists?(fee.id)
    body = response_json
    assert_equal legs.map(&:id).sort, body["transactions"].pluck("id").sort
    assert_equal [ "standard", nil ], body["transactions"].flat_map { |row| row.values_at("kind", "transfer") }.uniq
    assert_equal [ fee.id ], body["removed_transaction_ids"]
    assert_equal [ @checking ], Sync.where(syncable: [ @checking, @savings ]).map(&:syncable)
  end

  test "a transfer can be created again after its removal, even with the same key" do
    key = SecureRandom.uuid
    transfer = book_transfer(idempotency_key: key)
    remove(transfer)

    assert_difference("Transfer.count", 1) { book_transfer(idempotency_key: key) }
  end

  test "destroy a second time answers with not found" do
    transfer = book_transfer
    remove(transfer)
    remove(transfer)

    assert_response :not_found
    assert_equal "record_not_found", response_json["error"]
  end

  test "destroy needs the write scope" do
    transfer = book_transfer

    delete api_v1_transfer_url(transfer), headers: headers_for(@user, scope: "read")

    assert_response :forbidden
    assert Transfer.exists?(transfer.id)
  end

  test "an interrupted removal asks for another try" do
    transfer = book_transfer
    Transfer::Unlinker.any_instance.stubs(:unlink!).raises(ActiveRecord::Deadlocked)

    remove(transfer)

    assert_response :service_unavailable
    assert Transfer.exists?(transfer.id)
  end

  test "destroy leaves another family's transfer alone" do
    stranger = users(:empty)
    foreign = book_transfer(from: create_account("A", owner: stranger), to: create_account("B", owner: stranger))

    remove(foreign)

    assert_response :not_found
    assert Transfer.exists?(foreign.id)
  end

  test "destroy needs write access to one side only, and answers without the hidden one" do
    share(@savings, "full_control")
    transfer = book_transfer

    remove(transfer, as_user: @member)

    assert_response :success
    assert_equal [ transfer.inflow_transaction_id ], response_json["transactions"].pluck("id")
    assert_not Transfer.exists?(transfer.id)
  end

  test "destroy is forbidden with a read-only share or a fee in an account out of reach" do
    share(@savings, "read_only")
    plain = book_transfer
    remove(plain, as_user: @member)
    assert_response :forbidden

    @savings.account_shares.update_all(permission: "full_control")
    with_fee = book_transfer(amount: 50, source_fee_amount: 1)
    remove(with_fee, as_user: @member)
    assert_response :forbidden
    assert_equal 2, Transfer.where(id: [ plain.id, with_fee.id ]).count
  end

  test "a failed removal leaves everything as it was" do
    transfer = book_transfer(source_fee_amount: 1)
    fee = transfer.fee_transactions.sole
    # The transfer row goes last, after its sides and fees have been changed
    Transfer.any_instance.stubs(:destroy_row).raises(ActiveRecord::RecordNotDestroyed.new("no", transfer))

    remove(transfer)

    assert_response :unprocessable_entity
    assert Transaction.exists?(fee.id)
    assert_equal "funds_movement", transfer.outflow_transaction.reload.kind
  end

  private

    def remove(transfer, as_user: @user)
      delete api_v1_transfer_url(transfer), headers: headers_for(as_user)
    end
end
