# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountTradesControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper
  include AccountApiTestHelper

  setup do
    @account = accounts(:investment)
    @entry = entries(:trade)
    @trade = @entry.trade
    @api_key = create_api_key(users(:family_admin))
    @read_only_api_key = create_api_key(users(:family_admin), "read", source: "mobile")
  end

  test "lists the trades with every decimal" do
    @trade.update!(qty: BigDecimal("0.123456789012345678"), price: BigDecimal("1234.0123456789"), fee: BigDecimal("1.25"))
    interest = create_income("Interest", security: Security.cash_for(@account), date: 5.days.ago.to_date)

    get_trades(key: @read_only_api_key)
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal [ @trade.id, interest.entryable_id ], body["trades"].pluck("id")

    trade = body["trades"].first
    assert_equal "0.123456789012345678", trade["qty"]
    assert_equal "1234.0123456789", trade["price"]
    assert_equal "1.25", trade["fee"]
    assert_equal "AAPL", trade.dig("security", "ticker")
    assert_equal false, trade["linked"]
    assert_nil body["trades"].last["security"]
    assert_equal({ "can_edit" => true, "can_add" => true }, body["account"].slice("can_edit", "can_add"))
    assert_equal @account.traded_standard_securities.map(&:id), body["securities"].pluck("id")
    assert_equal 2, body.dig("pagination", "total_count")
  end

  test "new trades are offered where the web does" do
    get_trades(account: accounts(:crypto))
    assert_equal false, JSON.parse(response.body).dig("account", "can_add")

    get_trades(key: key_for_share(@account, "read_only"))
    assert_equal({ "can_edit" => false, "can_add" => false }, JSON.parse(response.body)["account"].slice("can_edit", "can_add"))
  end

  test "an edit keeps what it leaves out and recalculates the account" do
    assert_enqueued_with(job: SyncJob) { update_trade({ fee: "1.5" }) }
    assert_response :success

    @entry.reload
    assert_equal [ 10, 214, BigDecimal("1.5") ], [ @trade.reload.qty, @trade.price, @trade.fee ]
    assert_equal BigDecimal("2141.5"), @entry.amount
    assert_equal "Buy", @trade.investment_activity_label
    assert @entry.user_modified?
    assert_equal "2141.5", JSON.parse(response.body)["amount"]
  end

  test "turns a buy into a sale without losing decimals" do
    update_trade({ nature: "inflow", qty: "0.000000000000000001", price: "0.0000000001", fee: "2" })

    assert_equal BigDecimal("-0.000000000000000001"), @trade.reload.qty
    assert_equal BigDecimal("0.0000000001"), @trade.price
    assert_equal "Sell", @trade.investment_activity_label
    assert_equal 2, @entry.reload.amount
    assert_match(/\ASell/, @entry.name)
  end

  test "changes date, notes and exclusion alone" do
    update_trade({ date: 8.days.ago.to_date.to_s, notes: "Broker fee waived", excluded: true })

    @entry.reload
    assert_equal [ 8.days.ago.to_date, "Broker fee waived", true, 2140 ], [ @entry.date, @entry.notes, @entry.excluded, @entry.amount ]
    assert_equal 8.days.ago.to_date, Sync.ordered.first.window_start_date

    update_trade({ notes: "" })
    assert_nil @entry.reload.notes
  end

  test "keeps the side of an income's amount" do
    dividend = create_income("Dividend", security: securities(:aapl))
    fee = create_income("Fee", security: Security.cash_for(@account), amount: 5)
    other = create_income("Other", security: securities(:aapl), amount: -5)

    [ dividend, fee, other ].each { |entry| update_trade({ amount: "7.25" }, entry: entry) }

    assert_equal [ -7.25, 7.25, -7.25 ], [ dividend, fee, other ].map { |entry| entry.reload.amount.to_f }
  end

  test "an edit without a change does not protect the trade from its provider" do
    @entry.update!(name: Trade.build_name("buy", 10, "AAPL"))

    assert_no_enqueued_jobs(only: SyncJob) { update_trade({ qty: "10", price: "214", date: @entry.date.to_s }) }

    assert_response :success
    assert_not @entry.reload.user_modified?
  end

  test "saves nothing when a follow-up write fails" do
    Entry.any_instance.stubs(:mark_user_modified!).raises(ActiveRecord::RecordInvalid.new(@entry))

    assert_no_enqueued_jobs(only: SyncJob) do
      update_trade({ qty: "11" })
    end
    assert_api_error :unprocessable_entity, "validation_failed"
    assert_equal 10, @trade.reload.qty
    assert_equal 2140, @entry.reload.amount
  end

  test "refuses invalid values" do
    [
      { qty: "0" }, { qty: "-1" }, { qty: "abc" }, { qty: "" }, { qty: "1e16" }, { qty: "1e-19" }, { qty: "1e-999999999" }, { price: "-1" }, { price: "1e9" },
      { fee: "-1" }, { fee: "x" }, { nature: "sideways" }, { date: "31.12.2025" }, { date: "1950-01-01" },
      { excluded: "maybe" }, { amount: "5" }, { qty: "9999999999", price: "999999" }
    ].each do |trade|
      update_trade(trade)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
    assert_equal 10, @trade.reload.qty

    dividend = create_income("Dividend", security: securities(:aapl))
    [ { qty: "1" }, { amount: "-1" }, { amount: "" } ].each do |trade|
      update_trade(trade, entry: dividend)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "a trade that is not an object is a bad request" do
    [ "x", [ "x" ], nil ].each do |trade|
      update_trade(trade)
      assert_api_error :bad_request, "bad_request"
    end
  end

  test "works out the amount from the figures it stores" do
    update_trade({ qty: "1", price: "2.00000000004", fee: "1e-999999999" })

    assert_response :success
    assert_equal [ 2, 0, 2 ], [ @trade.reload.price, @trade.fee, @entry.reload.amount ]
  end

  test "only finds trades of this account" do
    update_trade({ notes: "x" }, entry: create_transaction(account: @account))
    assert_api_error :not_found, "not_found"

    update_trade({ notes: "x" }, account: accounts(:crypto))
    assert_api_error :not_found, "not_found"
    assert_nil @entry.reload.notes
  end

  test "another family finds neither the account nor the trade" do
    key = create_api_key(users(:empty))

    get_trades(key: key)
    assert_api_error :not_found, "not_found"
    update_trade({ notes: "x" }, key: key)
    assert_api_error :not_found, "not_found"
    assert_nil @entry.reload.notes
  end

  test "an edit needs write access and a write key" do
    %w[read_only read_write].each do |permission|
      update_trade({ notes: "x" }, key: key_for_share(@account, permission))
      assert_api_error :forbidden, "forbidden"
    end
    update_trade({ notes: "x" }, key: @read_only_api_key)
    assert_api_error :forbidden, "insufficient_scope"
    assert_nil @entry.reload.notes

    update_trade({ notes: "x" }, key: key_for_share(@account, "full_control"))
    assert_equal "x", @entry.reload.notes
  end

  test "requires authentication" do
    get "/api/v1/accounts/#{@account.id}/trades"
    assert_response :unauthorized
  end

  private

    def create_income(label, security:, amount: -5, date: Date.current)
      @account.entries.create!(
        name: label, date: date, amount: amount, currency: "USD",
        entryable: Trade.new(qty: 0, price: 0, currency: "USD", security: security, investment_activity_label: label)
      )
    end

    def get_trades(account: @account, key: @api_key)
      get "/api/v1/accounts/#{account.id}/trades", headers: api_headers(key)
    end

    def update_trade(trade, entry: @entry, account: @account, key: @api_key)
      patch "/api/v1/accounts/#{account.id}/trades/#{entry.entryable_id}",
        params: { trade: trade }, headers: api_headers(key), as: :json
    end
end
