# frozen_string_literal: true

require "test_helper"

class Api::V1::ValuationDeletionsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper
  include AccountApiTestHelper

  setup do
    @account = accounts(:depository)
    @entry = entries(:valuation)
    @api_key = create_api_key(users(:family_admin))
  end

  test "deletes the valuation and recalculates the account" do
    assert_difference [ "Entry.count", "Valuation.count" ], -1 do
      assert_enqueued_with(job: SyncJob) { delete_valuation }
    end

    assert_response :success
    assert_equal @account, Sync.ordered.first.syncable
  end

  test "a repeated request is not found" do
    2.times { delete_valuation }

    assert_api_error :not_found, "not_found"
  end

  test "only deletes valuations" do
    [ entries(:transaction), entries(:trade) ].each do |entry|
      assert_no_difference("Entry.count") { delete_valuation(entry) }
      assert_api_error :not_found, "not_found"
    end
  end

  test "needs write access to the account" do
    %w[read_only read_write].each do |permission|
      key = key_for_share(@account, permission)
      assert_no_difference("Entry.count") { delete_valuation(key: key) }
      assert_api_error :forbidden, "forbidden"
    end

    key = key_for_share(@account, "full_control")
    assert_difference("Entry.count", -1) { delete_valuation(key: key) }
  end

  test "another family's valuation is not found" do
    key = create_api_key(users(:empty))

    assert_no_difference("Entry.count") { delete_valuation(key: key) }
    assert_api_error :not_found, "not_found"
  end

  test "a read-only key and a missing key are refused" do
    key = create_api_key(users(:family_admin), "read", source: "mobile")
    assert_no_difference("Entry.count") { delete_valuation(key: key) }
    assert_api_error :forbidden, "insufficient_scope"

    delete "/api/v1/valuations/#{@entry.id}"
    assert_response :unauthorized
  end

  private

    def delete_valuation(entry = @entry, key: @api_key)
      delete "/api/v1/valuations/#{entry.id}", headers: api_headers(key)
    end
end
