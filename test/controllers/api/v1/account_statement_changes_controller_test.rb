# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountStatementChangesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @family = families(:dylan_family)
    @account = accounts(:depository)
    @statement = create_statement(account: nil)
    @key = create_api_key(users(:family_admin))
  end

  test "links a statement to the given account" do
    change :link, account_id: @account.id

    assert_response :success
    data = JSON.parse(response.body)["data"]
    assert_equal "linked", data["review_status"]
    assert_equal @account.id, data.dig("account", "id")
    assert_equal @account, @statement.reload.account
  end

  test "links a statement to the suggested account" do
    @statement.update_columns(suggested_account_id: @account.id, match_confidence: 0.9)

    change :link

    assert_response :success
    assert_equal @account, @statement.reload.account
    assert_nil @statement.suggested_account
  end

  test "linking needs an account the caller can write to" do
    change :link
    assert_api_error :unprocessable_entity, "validation_failed"

    outside_account = families(:empty).accounts.create!(
      name: "Other family", balance: 0, currency: "USD", accountable: Depository.new
    )
    [ outside_account.id, "not-a-uuid" ].each do |account_id|
      change :link, account_id: account_id
      assert_api_error :not_found, "not_found"
    end

    key = key_for_share(@account, "read_write")
    change :link, key: key, account_id: @account.id
    assert_api_error :forbidden, "forbidden"

    assert_nil @statement.reload.account
  end

  test "changes the details and looks for an account again" do
    AccountStatement::AccountMatcher.any_instance.stubs(:best_match).returns(stub(account: @account, confidence: 0.8))

    update_details(
      institution_name_hint: " Example Bank ", account_name_hint: "Everyday", account_last4_hint: "1234", currency: "eur",
      period_start_on: "2024-01-01", period_end_on: "2024-01-31", opening_balance: "-10.5", closing_balance: "20"
    )

    assert_response :success
    data = JSON.parse(response.body)["data"]
    assert_equal [ "Example Bank", "Everyday", "1234", "EUR" ], data.values_at("institution_name_hint", "account_name_hint", "account_last4_hint", "currency")
    assert_equal [ "2024-01-01", "2024-01-31", "-10.5", "20.0" ], data.values_at("period_start_on", "period_end_on", "opening_balance", "closing_balance")
    assert_equal @account.id, data.dig("suggested_account", "id")
    assert data["manageable"]

    update_details(account_name_hint: "")
    @statement.reload
    assert_nil @statement.account_name_hint
    assert_equal [ "Example Bank", BigDecimal("-10.5") ], [ @statement.institution_name_hint, @statement.opening_balance ]
  end

  test "refuses details that are not valid" do
    before = @statement.reload.attributes

    [
      { account_last4_hint: "12345" }, { period_start_on: "31.01.2024" }, { opening_balance: "ten" }, { closing_balance: "1e20" },
      { currency: "QQQ" }, { period_start_on: "2024-02-01", period_end_on: "2024-01-01" }
    ].each do |details|
      update_details(**details)
      assert_api_error :unprocessable_entity, "validation_failed"
    end

    assert_equal before, @statement.reload.attributes
  end

  test "unlinks a statement" do
    @statement.link_to_account!(@account)

    change :unlink

    assert_response :success
    assert_equal "unmatched", JSON.parse(response.body).dig("data", "review_status")
    assert_nil @statement.reload.account
  end

  test "rejects a suggestion" do
    @statement.update_columns(suggested_account_id: @account.id, match_confidence: 0.9)

    change :reject

    assert_response :success
    data = JSON.parse(response.body)["data"]
    assert_equal "rejected", data["review_status"]
    assert_nil data["suggested_account"]
    assert_nil @statement.reload.suggested_account
  end

  test "deletes a statement" do
    assert_difference("AccountStatement.count", -1) { delete_statement }
    assert_response :no_content

    delete_statement
    assert_api_error :not_found, "record_not_found"
  end

  test "keeps a statement an import uses" do
    @family.imports.create!(type: "TransactionImport", account_statement: @statement)

    assert_no_difference("AccountStatement.count") { delete_statement }
    assert_api_error :conflict, "in_use"

    AccountStatement.any_instance.stubs(:destroy).raises(ActiveRecord::InvalidForeignKey)
    delete_statement
    assert_api_error :conflict, "in_use"
  end

  test "a linked statement needs write access to its account" do
    @statement.link_to_account!(@account)
    target = accounts(:credit_card)
    target.account_shares.where(user: users(:family_member)).destroy_all
    target.share_with!(users(:family_member), permission: "full_control")

    assert_refused key_for_share(@account, "read_only"), :forbidden, "forbidden", account_id: target.id
  end

  test "statements the caller cannot see are not found" do
    @statement.link_to_account!(accounts(:other_asset))
    assert_refused create_api_key(users(:family_member)), :not_found, "record_not_found"
    assert_refused create_api_key(users(:empty)), :not_found, "record_not_found"
  end

  test "guests, read-only keys and missing keys are refused" do
    @statement.link_to_account!(@account)
    @account.share_with!(family_guest, permission: "full_control")
    assert_refused create_api_key(family_guest), :forbidden, "forbidden"
    assert_refused create_api_key(users(:family_admin), "read", source: "mobile"), :forbidden, "insufficient_scope"

    delete "/api/v1/account_statements/#{@statement.id}"
    assert_response :unauthorized
  end

  private

    def create_statement(account:)
      file = uploaded_file(filename: "statement.csv", content_type: "text/csv")
      AccountStatement.create_from_upload!(family: @family, account: account, file: file)
    end

    def change(action, key: @key, **params)
      patch "/api/v1/account_statements/#{@statement.id}/#{action}", params: params, headers: api_headers(key), as: :json
    end

    def update_details(key: @key, **details)
      patch "/api/v1/account_statements/#{@statement.id}", params: details, headers: api_headers(key), as: :json
    end

    def delete_statement(key: @key)
      delete "/api/v1/account_statements/#{@statement.id}", headers: api_headers(key)
    end

    def assert_refused(key, status, code, account_id: @account.id)
      before = @statement.reload.attributes

      %i[link unlink reject].each do |action|
        change action, key: key, account_id: account_id
        assert_api_error status, code
      end
      update_details(key: key, account_name_hint: "Changed")
      assert_api_error status, code
      delete_statement(key: key)
      assert_api_error status, code

      assert_equal before, @statement.reload.attributes
    end
end
