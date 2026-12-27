# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountStatementDetailsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @account = accounts(:depository)
    @statement = create_statement
    @key = create_api_key(users(:family_admin))
  end

  test "sends the file as it was uploaded" do
    fetch :download

    assert_response :success
    assert_equal @statement.original_file.download, response.body
    assert_equal "text/csv", response.media_type
    assert_match "statement.csv", response.headers["Content-Disposition"]
    assert_match "attachment", response.headers["Content-Disposition"]
  end

  test "compares the balances with those of the account" do
    @statement.update!(
      account: @account, currency: "USD", period_start_on: "2024-01-01", period_end_on: "2024-01-31", opening_balance: 100, closing_balance: 150
    )
    @account.balances.where(date: %w[2024-01-01 2024-01-31]).delete_all
    @account.balances.create!(date: "2024-01-01", currency: "USD", balance: 100, start_cash_balance: 100, start_non_cash_balance: 0)
    @account.balances.create!(date: "2024-01-31", currency: "USD", balance: 140, start_cash_balance: 140, start_non_cash_balance: 0)

    fetch :reconciliation

    assert_response :success
    data = JSON.parse(response.body)["data"]
    assert_equal "USD", data["currency"]
    assert_equal [ [ "opening_balance", true ], [ "closing_balance", false ], [ "period_movement", false ] ],
      data["checks"].map { |check| check.values_at("key", "matched") }
    assert_equal [ "150.0", "140.0", "10.0" ], data["checks"].second.values_at("statement_amount", "ledger_amount", "difference")
  end

  test "has nothing to compare without an account" do
    fetch :reconciliation

    assert_response :success
    assert_empty JSON.parse(response.body)["data"]["checks"]
  end

  test "everyone the account is shared with sees them, guests included" do
    @statement.link_to_account!(@account)
    @account.share_with!(family_guest, permission: "read_only")

    [ key_for_share(@account, "read_only"), create_api_key(family_guest), create_api_key(users(:family_admin), "read", source: "mobile") ].each do |key|
      %i[download reconciliation].each do |action|
        fetch action, key: key
        assert_response :success
      end
    end
  end

  test "statements the caller cannot see are not found" do
    assert_not_found create_api_key(family_guest)
    assert_not_found create_api_key(users(:empty))

    @statement.link_to_account!(accounts(:other_asset))
    assert_not_found create_api_key(users(:family_member))
  end

  test "a missing key is refused" do
    get "/api/v1/account_statements/#{@statement.id}/download"
    assert_response :unauthorized
  end

  private

    def create_statement
      AccountStatement.create_from_upload!(
        family: families(:dylan_family), account: nil, file: uploaded_file(filename: "statement.csv", content_type: "text/csv")
      )
    end

    def fetch(action, key: @key)
      get "/api/v1/account_statements/#{@statement.id}/#{action}", headers: api_headers(key)
    end

    def assert_not_found(key)
      %i[download reconciliation].each do |action|
        fetch action, key: key
        assert_api_error :not_found, "record_not_found"
      end
    end
end
