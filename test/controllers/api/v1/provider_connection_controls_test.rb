# frozen_string_literal: true

require "test_helper"

class Api::V1::ProviderConnectionControlsTest < ActionDispatch::IntegrationTest
  include SettingsApiTestHelper

  setup { @connection = mercury_items(:one) }

  test "tells each role what it may do with a connection" do
    SyncSchedule.assign(@connection, 60)
    @connection.syncs.create!(status: "syncing", syncing_at: Time.current)

    controls = controls_for(@admin, @connection)
    assert_equal [ true, true, true, 60 ], controls.values_at("can_sync", "can_cancel", "can_schedule", "sync_interval_minutes")
    assert controls["next_sync_at"].present?

    [ @member, @guest ].each do |user|
      assert_equal [ false, false, false ], controls_for(user, @connection).values_at("can_sync", "can_cancel", "can_schedule")
    end
  end

  test "offers no cancelling while nothing runs" do
    @connection.syncs.create!(status: "completed", completed_at: Time.current)

    assert_equal false, controls_for(@admin, @connection)["can_cancel"]
  end

  test "offers no sync where a login in the browser is needed" do
    [ true, false ].each do |ready|
      TradeRepublicItem.any_instance.stubs(:ready_for_sync?).returns(ready)
      assert_equal ready, controls_for(@admin, trade_republic_items(:configured_item))["can_sync"]
    end
  end

  test "lists every connection, and tells which the web shows" do
    member = create_connection(owner: @member)
    shared = create_connection(owner: @admin, account: account_of(@admin, shared: true))
    hidden = create_connection(owner: @admin, account: account_of(@admin, shared: false))
    hidden_own = create_connection(owner: @member, account: account_of(@admin, shared: false))

    visible = ->(user) { [ member, shared, hidden, hidden_own ].map { |item| connection_for(user, item)["visible"] } }
    assert_equal [ true, true, true, true ], visible.call(@admin)
    assert_equal [ true, true, false, false ], visible.call(@member)
    assert_equal [ false, false, false, false ], visible.call(@guest)
  end

  test "a cancelled sync has not failed" do
    sync = @connection.syncs.create!(status: "syncing", syncing_at: Time.current)
    sync.request_cancel!
    assert_equal [ "stale", nil ], latest_sync.values_at("status", "error")

    parent = @family.syncs.create!(status: "syncing", syncing_at: Time.current)
    @connection.syncs.create!(parent: parent)
    parent.request_cancel!
    assert_equal [ "stale", nil ], latest_sync.values_at("status", "error")

    @connection.syncs.create!(status: "stale")
    assert latest_sync["error"].present?
  end

  private

    def latest_sync = connection_for(@admin, @connection)["sync"]["latest"]

    def create_connection(owner:, account: nil)
      id = SecureRandom.hex(4)
      item = PlaidItem.create!(family: @family, plaid_id: "item_#{id}", access_token: "token", name: "Bank", owner: owner)
      return item unless account

      linked = item.plaid_accounts.create!(name: "Feed", plaid_id: "account_#{id}", plaid_type: "depository", currency: "USD", current_balance: 1)
      AccountProvider.create!(account: account, provider: linked)
      item
    end

    def account_of(owner, shared:)
      account = Account.create!(family: @family, owner: owner, name: "Account", balance: 1, currency: "USD", accountable: Depository.new)
      account.account_shares.destroy_all
      account.share_with!(@member, permission: "read_only") if shared
      account
    end

    def controls_for(user, connection) = connection_for(user, connection).fetch("controls")

    def connection_for(user, connection)
      get "/api/v1/provider_connections", headers: key_headers(user, "read")
      assert_response :success
      # Fixtures of different providers share their ids
      wanted = [ connection.class.name, connection.id ]
      response.parsed_body["data"].find { |candidate| candidate.values_at("provider_type", "id") == wanted }
    end
end
