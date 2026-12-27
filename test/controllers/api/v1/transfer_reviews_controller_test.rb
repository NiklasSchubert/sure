# frozen_string_literal: true

require "test_helper"

class Api::V1::TransferReviewsControllerTest < ActionDispatch::IntegrationTest
  include TransferApiTestHelper, EntriesTestHelper, ActiveJob::TestHelper

  setup do
    set_up_transfer_api
    transfers(:one).destroy!
    @first = suggest_transfer(100)
    @second = suggest_transfer(200)
  end

  test "lists what waits for an answer, with both sides" do
    @second.confirm!

    get api_v1_transfer_review_url, headers: headers_for(@user, scope: "read")

    assert_response :success
    assert_equal [ true, true ], response_json.values_at("enabled", "can_switch")
    assert_equal [ @first.id ], response_json["transfers"].pluck("id")
    shown = response_json["transfers"].first
    assert_equal true, shown["can_answer"]
    assert_equal [ "Checking", 10_000 ], [ shown.dig("outflow_transaction", "account", "name"), shown.dig("outflow_transaction", "amount_cents") ]
    assert_equal [ "Savings", -10_000 ], [ shown.dig("inflow_transaction", "account", "name"), shown.dig("inflow_transaction", "amount_cents") ]
    assert_equal 1, response_json.dig("pagination", "total_count")
  end

  test "shows a member only matches between accounts shared with them" do
    get api_v1_transfer_review_url, headers: headers_for(@member)
    assert_empty response_json["transfers"]

    share(@checking, "full_control")
    get api_v1_transfer_review_url, headers: headers_for(@member)
    assert_empty response_json["transfers"]

    share(@savings, "read_write")
    get api_v1_transfer_review_url, headers: headers_for(@member)
    assert_equal [ false, false ], response_json["transfers"].pluck("can_answer")
    assert_equal false, response_json["can_switch"]
  end

  test "confirms the chosen matches" do
    answer "confirmed", [ @first, @second ]

    assert_response :success
    assert_equal 2, response_json["answered_count"]
    assert_equal %w[confirmed confirmed], [ @first, @second ].map { |transfer| transfer.reload.status }
    assert_equal "funds_movement", @first.outflow_transaction.reload.kind
  end

  test "rejects a match for good and leaves the others" do
    answer "rejected", [ @first ]

    assert_equal 1, response_json["answered_count"]
    assert_not Transfer.exists?(@first.id)
    assert RejectedTransfer.exists?(outflow_transaction_id: @first.outflow_transaction_id)
    assert @second.reload.pending?
  end

  test "leaves out what the user may not answer and what was answered meanwhile" do
    @second.confirm!
    share(@checking, "full_control")
    share(@savings, "read_write")

    answer "rejected", [ @first ], user: @member
    assert_equal 0, response_json["answered_count"]
    assert @first.reload.pending?

    answer "rejected", [ @second ]
    assert_equal 0, response_json["answered_count"]
    assert @second.reload.confirmed?
  end

  test "refuses an unknown answer and a selection that is none" do
    [ { status: "pending", transfer_ids: [ @first.id ] },
      { status: "confirmed", transfer_ids: [] },
      { status: "confirmed" },
      { status: "confirmed", transfer_ids: [ "nope" ] } ].each do |body|
      post api_v1_transfer_review_url, params: body, headers: headers_for(@user), as: :json
      assert_response :unprocessable_entity
      assert_equal "validation_failed", response_json["error"]
    end
    assert @first.reload.pending?
  end

  test "an admin switches matching off, which removes what waits, and on again" do
    switch false

    assert_response :success
    assert_equal({ "enabled" => false }, response_json)
    assert @family.reload.auto_match_transfers_disabled?
    assert_not Transfer.exists?(@first.id)
    assert_not RejectedTransfer.exists?(outflow_transaction_id: @first.outflow_transaction_id)

    assert_enqueued_with(job: AutoMatchTransfersJob, args: [ @family ]) { switch true }
    assert_not @family.reload.auto_match_transfers_disabled?
  end

  test "a member and a guest cannot switch matching" do
    [ @member, family_guest ].each do |user|
      switch false, user: user
      assert_response :forbidden
      assert_equal "forbidden", response_json["error"]
    end
    assert_not @family.reload.auto_match_transfers_disabled?
    assert @first.reload.pending?
  end

  test "switching needs true or false" do
    switch "off"

    assert_response :unprocessable_entity
    assert_not @family.reload.auto_match_transfers_disabled?
  end

  test "needs a key, and the write scope to change anything" do
    get api_v1_transfer_review_url
    assert_response :unauthorized

    answer "confirmed", [ @first ], scope: "read"
    assert_response :forbidden
    switch false, scope: "read"
    assert_response :forbidden
    assert @first.reload.pending?
  end

  private

    def suggest_transfer(amount)
      outflow = create_transaction(account: @checking, amount: amount)
      inflow = create_transaction(account: @savings, amount: -amount)
      Transfer.create!(outflow_transaction: outflow.transaction, inflow_transaction: inflow.transaction)
    end

    def answer(status, transfers, user: @user, scope: "read_write")
      post api_v1_transfer_review_url, params: { status: status, transfer_ids: transfers.map(&:id) },
                                       headers: headers_for(user, scope: scope), as: :json
    end

    def switch(enabled, user: @user, scope: "read_write")
      patch api_v1_transfer_review_url, params: { enabled: enabled }, headers: headers_for(user, scope: scope), as: :json
    end
end
