# frozen_string_literal: true

require "test_helper"

class Api::V1::TransactionBulkUpdatesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper, EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = accounts(:depository)
    @merchant = @family.merchants.create!(name: "Corner shop")
    @entries = [ create_transaction(notes: "Old"), create_transaction(date: 3.days.ago.to_date) ]
    @key = create_api_key(@user)
  end

  test "sets date, merchant and notes on all of them and answers with them" do
    date = 5.days.ago.to_date
    bulk_update date: date.iso8601, merchant_id: @merchant.id, notes: "Same trip"

    assert_response :success
    assert_equal 2, response.parsed_body["updated_count"]
    assert_equal @entries.map(&:entryable_id).sort, response.parsed_body["transactions"].pluck("id").sort
    assert_equal [ date.iso8601 ], response.parsed_body["transactions"].pluck("date").uniq
    @entries.each do |entry|
      entry.reload
      assert_equal [ date, "Same trip", @merchant, true ],
                   [ entry.date, entry.notes, entry.transaction.merchant, entry.user_modified? ]
    end
  end

  test "leaves alone what is missing or blank" do
    dates = @entries.map(&:date)

    bulk_update merchant_id: @merchant.id, notes: "", date: nil

    assert_response :success
    assert_equal dates, @entries.map { |entry| entry.reload.date }
    assert_equal "Old", @entries.first.notes
  end

  test "refuses wrong values and changes nothing" do
    foreign_merchant = families(:empty).merchants.create!(name: "Foreign")

    [ {}, { notes: " " }, { date: "31.12.2026" }, { date: [ "2026-01-01" ] }, { merchant_id: foreign_merchant.id },
      { merchant_id: "nope" }, { notes: { a: 1 } } ].each do |changes|
      bulk_update(**changes)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
    [ nil, [], "x", [ "x" ] ].each do |ids|
      post api_v1_transaction_bulk_update_url, params: { transaction_ids: ids, notes: "New" }, headers: api_headers(@key), as: :json
      assert_api_error :unprocessable_entity, "validation_failed"
    end
    assert_equal "Old", @entries.first.reload.notes
  end

  test "gives a share only the fields it allows" do
    dates = @entries.map(&:date)
    @key = key_for_share(@account, "read_write")

    bulk_update date: 9.days.ago.to_date.iso8601, notes: "Shared"

    assert_equal 2, response.parsed_body["updated_count"]
    assert_equal dates, @entries.map { |entry| entry.reload.date }
    assert_equal %w[Shared Shared], @entries.map(&:notes)
  end

  test "changes nothing in an account the user can only read or not see" do
    @key = key_for_share(@account, "read_only")
    bulk_update notes: "Sneaky"
    assert_response :success
    assert_equal 0, response.parsed_body["updated_count"]
    assert_equal 2, response.parsed_body["transactions"].size

    @account.account_shares.destroy_all
    bulk_update notes: "Sneaky"
    assert_equal [ 0, [] ], response.parsed_body.values_at("updated_count", "transactions")
    assert_equal "Old", @entries.first.reload.notes
  end

  test "keeps the date and merchant of a transfer" do
    transfer = transfers(:one)
    entry = transfer.outflow_transaction.entry
    date = entry.date

    @entries = [ entry ]
    bulk_update date: 9.days.ago.to_date.iso8601, merchant_id: @merchant.id, notes: "Moved"

    entry.reload
    assert_equal [ date, nil, "Moved" ], [ entry.date, entry.transaction.merchant_id, entry.notes ]
  end

  test "skips a split transaction, and its parts keep their date" do
    parent = @entries.first
    parts = parent.split!([ { name: "Part", amount: 60, category_id: nil }, { name: "Rest", amount: parent.amount - 60, category_id: nil } ])
    date = parent.date

    @entries = [ parent, *parts ]
    bulk_update date: 9.days.ago.to_date.iso8601, merchant_id: @merchant.id, notes: "Shared"

    assert_response :success
    assert_equal 2, response.parsed_body["updated_count"]
    parent.reload
    assert_equal [ date, nil, "Old" ], [ parent.date, parent.transaction.merchant_id, parent.notes ]
    parts.each do |part|
      part.reload
      assert_equal [ date, @merchant.id, "Shared" ], [ part.date, part.transaction.merchant_id, part.notes ]
    end
  end

  test "needs a key with the write scope" do
    post api_v1_transaction_bulk_update_url, params: { transaction_ids: [ @entries.first.entryable_id ], notes: "New" }, as: :json
    assert_response :unauthorized

    @key = create_api_key(@user, "read")
    bulk_update notes: "New"
    assert_api_error :forbidden, "insufficient_scope"
  end

  private

    def bulk_update(**changes)
      post api_v1_transaction_bulk_update_url, params: { transaction_ids: @entries.map(&:entryable_id), **changes },
                                               headers: api_headers(@key), as: :json
    end
end
