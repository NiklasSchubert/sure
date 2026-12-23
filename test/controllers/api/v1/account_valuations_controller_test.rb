# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountValuationsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper
  include AccountApiTestHelper

  setup do
    @user = users(:family_admin)
    @account = accounts(:depository)
    @account.entries.destroy_all
    @account.balances.delete_all
    @api_key = create_api_key(@user)
    @read_only_api_key = create_api_key(@user, "read", source: "mobile")
  end

  test "lists the updates newest first with unformatted amounts" do
    older = create_valuation(account: @account, amount: BigDecimal("1234.5678"), date: 9.days.ago.to_date, notes: "Statement")
    newer = create_valuation(account: @account, amount: -20, date: 2.days.ago.to_date, kind: "opening_anchor")
    create_valuation(account: accounts(:other_asset))
    create_transaction(account: @account)

    get_valuations(key: @read_only_api_key)
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal [ newer.id, older.id ], body["valuations"].pluck("id")
    assert_equal [ "-20.0", "1234.5678" ], body["valuations"].pluck("amount")
    assert_equal %w[opening_anchor reconciliation], body["valuations"].pluck("kind")
    assert_equal "Statement", body["valuations"].last["notes"]
    assert_equal @account.balance.to_s("F"), body.dig("account", "balance")
    assert_equal true, body.dig("account", "can_edit")
    assert_equal true, body.dig("account", "can_add")
  end

  test "pages the updates" do
    entries = [ 1, 2, 3 ].map { |days| create_valuation(account: @account, date: days.days.ago.to_date) }

    pages = [ 1, 2 ].map do |page|
      get_valuations(params: { page: page, per_page: 2 })
      JSON.parse(response.body)
    end

    assert_equal entries.map(&:id), pages.flat_map { |page| page["valuations"].pluck("id") }
    assert_equal 2, pages.first.dig("pagination", "total_pages")
  end

  test "a new balance is not offered where a provider reports it" do
    get_valuations(account: accounts(:connected))

    assert_equal true, JSON.parse(response.body).dig("account", "can_edit")
    assert_equal false, JSON.parse(response.body).dig("account", "can_add")
  end

  test "a read-only share can list but neither edit nor preview" do
    key = key_for_share(@account, "read_only")

    get_valuations(key: key)
    assert_response :success
    assert_equal false, JSON.parse(response.body).dig("account", "can_edit")

    preview({ amount: "10", date: Date.current.to_s }, key: key)
    assert_api_error :forbidden, "forbidden"
  end

  test "another family's and an unshared account are not found" do
    get_valuations(key: create_api_key(users(:empty)))
    assert_api_error :not_found, "not_found"

    get_valuations(account: accounts(:investment), key: create_api_key(users(:family_member)))
    assert_api_error :not_found, "not_found"

    get "/api/v1/accounts/nonsense/valuations", headers: api_headers(@api_key)
    assert_api_error :not_found, "not_found"
  end

  test "requires authentication" do
    get "/api/v1/accounts/#{@account.id}/valuations"
    assert_response :unauthorized
  end

  test "a preview saves nothing and names the balance before" do
    @account.balances.create!(date: Date.current, balance: 900, cash_balance: 900, start_cash_balance: 900, currency: "USD", flows_factor: 1)

    assert_no_difference "Entry.count" do
      assert_no_enqueued_jobs(only: SyncJob) { preview({ amount: "1000.25", date: Date.current.to_s }) }
    end
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal "1000.25", body["new_balance"]
    assert_equal "900.0", body["old_balance"]
    assert_nil body.fetch("holdings_value")
    assert_nil body.fetch("cash_balance")
    assert_nil body.fetch("replaces")
  end

  test "a preview for an investment splits the balance like the web's dialog" do
    account = accounts(:investment)
    account.balances.delete_all
    account.balances.create!(
      date: Date.current, balance: 1000, cash_balance: 400,
      start_cash_balance: 400, start_non_cash_balance: 600, currency: "USD", flows_factor: 1
    )

    preview({ amount: "1500", date: Date.current.to_s }, account: account)

    body = JSON.parse(response.body)
    assert_equal "600.0", body["holdings_value"]
    assert_equal "900.0", body["cash_balance"]
  end

  test "a preview names the update a new one would overwrite" do
    existing = create_valuation(account: @account, amount: 700, date: 3.days.ago.to_date)

    preview({ amount: "800", date: 3.days.ago.to_date.to_s })

    assert_equal({ "id" => existing.id, "amount" => "700.0", "kind" => "reconciliation" }, JSON.parse(response.body)["replaces"])
    assert_equal 700, existing.reload.amount
  end

  test "an update keeps its own date but cannot move onto another's" do
    entry = create_valuation(account: @account, amount: 700, date: 3.days.ago.to_date)
    create_valuation(account: @account, date: 5.days.ago.to_date)

    preview({ amount: "800", date: 3.days.ago.to_date.to_s, valuation_id: entry.id })
    assert_response :success
    assert_nil JSON.parse(response.body).fetch("replaces")
    assert_equal 700, entry.reload.amount

    preview({ amount: "800", date: 5.days.ago.to_date.to_s, valuation_id: entry.id })
    assert_api_error :unprocessable_entity, "date_taken"
  end

  test "a preview refuses an update of another account" do
    other = create_valuation(account: accounts(:other_asset))

    [ other.id, SecureRandom.uuid, "nonsense" ].each do |id|
      preview({ amount: "800", date: Date.current.to_s, valuation_id: id })
      assert_api_error :not_found, "not_found"
    end
  end

  test "a preview refuses invalid amounts and dates" do
    today = Date.current.to_s
    [
      { amount: "abc", date: today }, { amount: "", date: today }, { amount: "1e15", date: today },
      { amount: "10", date: "31.12.2025" }, { amount: "10" }, { amount: "10", date: Date.tomorrow.to_s },
      { amount: "10", date: 31.years.ago.to_date.to_s }
    ].each do |valuation|
      preview(valuation)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "a preview rounds as the balance is stored" do
    { "1e-999999999" => "0.0", "10.00005" => "10.0001" }.each do |amount, stored|
      preview({ amount: amount, date: Date.current.to_s })
      assert_response :success
      assert_equal stored, JSON.parse(response.body)["new_balance"]
    end

    [ "999999999999999.99995", "1e999999999" ].each do |amount|
      preview({ amount: amount, date: Date.current.to_s })
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "a valuation that is not an object is a bad request" do
    [ "x", [ "x" ], nil ].each do |valuation|
      preview(valuation)
      assert_api_error :bad_request, "bad_request"
    end
  end

  private

    def get_valuations(account: @account, key: @api_key, params: {})
      get "/api/v1/accounts/#{account.id}/valuations", params: params, headers: api_headers(key)
    end

    def preview(valuation, account: @account, key: @api_key)
      post "/api/v1/accounts/#{account.id}/valuations/preview",
        params: { valuation: valuation }, headers: api_headers(key), as: :json
    end
end
