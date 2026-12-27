# frozen_string_literal: true

require "test_helper"

class Api::V1::ProviderConnectionSyncsControllerTest < ActionDispatch::IntegrationTest
  include SettingsApiTestHelper

  setup { @connection = mercury_items(:one) }

  test "admins sync a connection at once, and only once" do
    assert_difference -> { @connection.syncs.count }, 1 do
      2.times do
        sync_now(@admin, @connection)
        assert_response :accepted
      end
    end
  end

  test "members and guests sync only what the web lets them" do
    [ @member, @guest ].each do |user|
      assert_no_difference("Sync.count") { sync_now(user, @connection) }
      assert_api_error :forbidden, "forbidden"
    end

    plaid = plaid_items(:one)
    plaid.update!(owner: @member)
    PlaidItem.any_instance.expects(:sync_later_with_provider_refresh).once
    sync_now(@member, plaid)
    assert_response :accepted

    sync_now(@guest, plaid)
    assert_api_error :forbidden, "forbidden"
  end

  test "leaves connections that need a login to the browser" do
    connection = trade_republic_items(:configured_item)
    TradeRepublicItem.any_instance.stubs(:ready_for_sync?).returns(false)

    assert_no_difference("Sync.count") { sync_now(@admin, connection) }
    assert_api_error :conflict, "browser_required"
  end

  test "finds only connections of the household that stay" do
    other = MercuryItem.create!(family: families(:empty), name: "Other", token: "other-token")
    sync_now(@admin, other)
    assert_api_error :not_found, "record_not_found"

    sync_now(@admin, @connection, type: "User")
    assert_api_error :not_found, "record_not_found"

    @connection.update!(scheduled_for_deletion: true)
    sync_now(@admin, @connection)
    assert_api_error :not_found, "record_not_found"
  end

  test "needs the write scope" do
    assert_no_difference("Sync.count") { post sync_path(@connection), headers: key_headers(@admin, "read"), as: :json }
    assert_response :forbidden
  end

  private

    def sync_path(connection, type: connection.class.name)
      "/api/v1/provider_connections/#{connection.id}/sync?provider_type=#{type}"
    end

    def sync_now(user, connection, type: connection.class.name)
      post sync_path(connection, type: type), headers: key_headers(user), as: :json
    end
end
