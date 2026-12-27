# frozen_string_literal: true

require "test_helper"

class Api::V1::RecurringTransferMarksControllerTest < ActionDispatch::IntegrationTest
  include TransferApiTestHelper

  setup do
    set_up_transfer_api
    @transfer = book_transfer
  end

  test "marks a transfer once" do
    assert_difference -> { @family.recurring_transactions.count }, 1 do
      mark
      assert_response :created
      mark
      assert_response :conflict
    end

    assert_equal "conflict", response_json["error"]
    series = @family.recurring_transactions.order(:created_at).last
    assert_equal [ @checking, @savings, true ], [ series.account, series.destination_account, series.manual? ]
  end

  test "is refused while recurring transactions are switched off, and the details say so" do
    assert_equal true, can_mark?(@user)
    @family.update!(recurring_transactions_disabled: true)

    mark

    assert_response :forbidden
    assert_equal "recurring_disabled", response_json["error"]
    assert_equal false, can_mark?(@user)
  end

  test "needs full access to both accounts" do
    share(@checking, "full_control")
    savings_share = share(@savings, "read_write")

    assert_equal false, can_mark?(@member)
    mark user: @member
    assert_response :forbidden
    assert_equal "forbidden", response_json["error"]

    savings_share.update!(permission: "full_control")
    assert_equal true, can_mark?(@member)
    mark user: @member
    assert_response :created
  end

  test "another family's transfer and an unknown id are not found" do
    stranger = users(:empty)
    foreign = book_transfer(from: create_account("A", owner: stranger), to: create_account("B", owner: stranger))

    [ foreign.id, SecureRandom.uuid, "nope" ].each do |id|
      post mark_as_recurring_api_v1_transfer_url(id), headers: headers_for(@user)
      assert_response :not_found
    end
  end

  test "needs a key with the write scope" do
    post mark_as_recurring_api_v1_transfer_url(@transfer)
    assert_response :unauthorized

    mark scope: "read"
    assert_response :forbidden
    assert_equal "insufficient_scope", response_json["error"]
  end

  test "tells when the series cannot be saved" do
    RecurringTransaction.stubs(:create_from_transfer).raises(ActiveRecord::RecordInvalid)

    mark

    assert_response :unprocessable_entity
    assert_equal "validation_failed", response_json["error"]
  end

  private

    def mark(user: @user, scope: "read_write")
      post mark_as_recurring_api_v1_transfer_url(@transfer), headers: headers_for(user, scope: scope)
    end

    def can_mark?(user)
      get api_v1_transfer_details_url(@transfer), headers: headers_for(user)
      response_json["can_mark_as_recurring"]
    end
end
