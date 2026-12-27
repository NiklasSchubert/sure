# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountChangesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper
  include ActiveJob::TestHelper

  setup do
    @admin = users(:family_admin)
    @member = users(:family_member)
    @account = accounts(:depository)
    @api_key = create_api_key(@admin)
  end

  test "creates every type with its details" do
    {
      depository: { subtype: "savings", type_details: {} },
      investment: { subtype: "brokerage", type_details: {} },
      crypto: { subtype: "wallet", type_details: { tax_treatment: "tax_exempt" } },
      vehicle: { type_details: { make: "VW", model: "Golf", year: 2020, mileage_value: 1000, mileage_unit: "km" } },
      property: { subtype: "apartment", type_details: { year_built: 1990, area_value: 80, area_unit: "sqm" } },
      other_asset: { type_details: {} },
      credit_card: { type_details: { available_credit: "5000.5", apr: "19.9", due_day: 12, expiration_date: "2030-01-31" } },
      loan: { subtype: "mortgage", type_details: { interest_rate: "3.5", rate_type: "fixed", term_months: 360 } },
      other_liability: { type_details: {} }
    }.each do |type, attributes|
      create_account(account_type: type, name: "New #{type}", balance: "1234.56", currency: "EUR", **attributes)

      assert_response :created, "#{type}: #{response.body}"
      assert_equal type.to_s, answer["account_type"]
      assert_equal "active", answer["status"]
      assert_equal "1234.56", answer["balance_decimal"]
      assert_equal "EUR", answer["currency"]
      assert_equal attributes[:subtype], answer["subtype"] if attributes[:subtype]
      assert_details attributes[:type_details], answer["type_details"]

      account = Account.find(answer["id"])
      assert_equal @admin, account.owner
      assert_equal @admin.family, account.family
    end
  end

  test "a new account opens on the submitted date and starts a sync" do
    assert_enqueued_with(job: SyncJob) do
      create_account(account_type: "depository", name: "Old one", balance: "10", opening_balance_date: "2020-05-06")
    end

    account = Account.find(answer["id"])
    assert_equal Date.new(2020, 5, 6), account.opening_anchor_date
    assert_equal @admin.family.currency, account.currency
  end

  test "a new property keeps its address and its purchase date" do
    create_account(
      account_type: "property", name: "Flat", balance: "250000", opening_balance_date: "2019-03-01",
      type_details: { address: { line1: "Main Street 1", locality: "Berlin", country: "DE" } }
    )

    assert_response :created
    assert_equal "Berlin", answer.dig("type_details", "address", "locality")
    assert_equal Date.new(2019, 3, 1), Account.find(answer["id"]).opening_anchor_date
  end

  test "a loan opens with what was borrowed on the day it started" do
    create_account(
      account_type: "loan", name: "House", balance: "90000",
      type_details: { initial_balance: "100000", start_date: "2022-01-01" }
    )

    account = Account.find(answer["id"])
    assert_equal 100_000, account.opening_anchor_balance
    assert_equal Date.new(2022, 1, 1), account.opening_anchor_date
    assert_equal "90000.0", answer["balance_decimal"]
  end

  test "refuses what the forms cannot send" do
    valid = { account_type: "depository", name: "Checking", balance: "1" }
    [
      { account_type: "piggy_bank" }, { account_type: nil }, { name: " " }, { balance: "" }, { balance: "12abc" },
      { currency: "ABC" }, { subtype: "mortgage" }, { opening_balance_date: "yesterday" },
      { opening_balance_date: 1.day.from_now.to_date.iso8601 }, { balance: "1e30" },
      { account_type: "credit_card", type_details: { due_day: 40 } },
      { account_type: "credit_card", type_details: { apr: "much" } },
      { account_type: "crypto", type_details: { tax_treatment: "none" } },
      { account_type: "loan", type_details: { term_months: "99999999999" } },
      { account_type: "loan", type_details: { start_date: "2022-13-01" } }
    ].each do |invalid|
      assert_no_difference("Account.count", invalid.inspect) { create_account(**valid, **invalid) }
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "a member and a guest create accounts of their own, as on the web" do
    %w[member guest].each do |role|
      @member.update!(role: role)
      create_account(account_type: "depository", name: "Mine", balance: "1", key: create_api_key(@member))

      assert_response :created
      assert_equal @member, Account.find(answer["id"]).owner
    end
  end

  test "changes the fields of the form and leaves the others" do
    @account.update!(institution_name: "Old Bank")

    change_account(name: "Renamed", notes: "Joint", subtype: "savings", exclude_from_reports: true)

    assert_response :success
    @account.reload
    assert_equal [ "Renamed", "Joint", "savings", true, "Old Bank" ],
      [ @account.name, @account.notes, @account.subtype, @account.exclude_from_reports?, @account.institution_name ]
  end

  test "a new balance is recorded and starts a sync" do
    assert_enqueued_with(job: SyncJob) { change_account(balance: "4321") }

    assert_response :success
    assert_equal 4321, @account.reload.balance
  end

  test "an unchanged balance records nothing" do
    assert_no_difference("Valuation.count") { change_account(balance: @account.balance.to_s, name: "Renamed") }
    assert_equal "Renamed", @account.reload.name
  end

  test "changes a property's value, address and details at once" do
    property = accounts(:property)

    change_account(property, balance: "600000", type_details: { year_built: 2001, address: { locality: "Bonn" } })

    assert_response :success
    assert_equal 600_000, property.reload.balance
    assert_equal 2001, property.property.year_built
    assert_equal "Bonn", property.property.address.locality
  end

  test "a new currency alone records a property's value in it" do
    property = accounts(:property)
    value = property.balance

    assert_enqueued_with(job: SyncJob) { change_account(property, currency: "EUR") }

    assert_response :success
    valuation = property.reload.entries.valuations.find_by!(date: Date.current)
    assert_equal [ "EUR", value, "EUR", value ],
      [ property.currency, property.balance, valuation.currency, valuation.amount ]
  end

  test "keeps the parts of an address that were left out" do
    property = accounts(:property)
    address = property.property.address

    change_account(property, type_details: { address: { locality: "Bonn" } })

    assert_response :success
    assert_equal address, property.property.reload.address
    assert_equal [ "Bonn", "123 Main Street", "Apt 4B", "90001" ],
      property.property.address.values_at(:locality, :line1, :line2, :postal_code)
  end

  test "a value completes a property whose setup was left on the web" do
    draft = Property::Form.create_draft!(
      { name: "Cabin", accountable_type: "Property", accountable_attributes: {} }.with_indifferent_access,
      family: @admin.family, owner: @admin
    ).account
    get "/api/v1/accounts/#{draft.id}/details", headers: api_headers(@api_key)
    assert_equal Date.current.iso8601, answer.dig("type_details", "purchase_date")

    change_account(draft, name: "Cabin", balance: "50000", opening_balance_date: "2021-01-01")

    assert_response :success
    assert_equal "active", answer["status"]
    assert_equal Date.new(2021, 1, 1), draft.reload.opening_anchor_date
  end

  test "moves the purchase price and date of a vehicle" do
    vehicle = accounts(:vehicle)
    vehicle.set_opening_anchor_balance(balance: 20_000, date: Date.new(2022, 1, 1))

    change_account(vehicle, type_details: { initial_balance: "21000", initial_balance_shown: "20000", purchase_date: "2021-06-01" })

    assert_response :success
    assert_equal({ "initial_balance" => "21000.0", "purchase_date" => "2021-06-01" }, answer["type_details"].slice("initial_balance", "purchase_date"))
  end

  test "replaces the rate changes of a loan only with the schedule they were read from" do
    loan = accounts(:loan)
    loan.loan.update!(rate_type: "variable", interest_rate: 3, start_date: Date.new(2022, 1, 1))
    changes = [ { effective_date: "2023-01-01", rate: "4.5" } ]

    change_account(loan, type_details: { rate_changes: changes })
    assert_api_error :unprocessable_entity, "validation_failed"

    change_account(loan, type_details: { rate_changes: changes, rate_schedule_snapshot: loan.loan.rate_schedule_snapshot })
    assert_response :success
    assert_equal [ { "effective_date" => "2023-01-01", "rate" => "4.5" } ], answer.dig("type_details", "rate_changes")

    change_account(loan, type_details: { rate_changes: [], rate_schedule_snapshot: answer.dig("type_details", "rate_schedule_snapshot") })
    assert_equal [], answer.dig("type_details", "rate_changes")
  end

  test "a new cost basis method applies to accounts with trades only" do
    investment = accounts(:investment)
    assert_enqueued_with(job: SyncJob) { change_account(investment, cost_basis_method: "fifo") }
    assert_equal "fifo", investment.reload.cost_basis_method

    change_account(cost_basis_method: "fifo")
    assert_equal "average", @account.reload.cost_basis_method

    change_account(investment, cost_basis_method: "newest")
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "a connected account keeps the balance and currency of its provider" do
    connected = accounts(:connected)

    [ { balance: "5" }, { currency: "EUR" } ].each do |change|
      change_account(connected, name: "Renamed", **change)
      assert_api_error :unprocessable_entity, "validation_failed"
      assert_not_equal "Renamed", connected.reload.name
    end

    change_account(connected, name: "Renamed")
    assert_response :success
    assert_equal "Renamed", connected.reload.name
  end

  test "changes how a provider's card balance is read" do
    card = accounts(:credit_card)
    item = @admin.family.enable_banking_items.create!(name: "Bank", country_code: "DE", application_id: "app", client_certificate: "cert")
    provider_account = item.enable_banking_accounts.create!(name: "Card", uid: "card", currency: "USD")
    AccountProvider.create!(account: card, provider: provider_account)

    change_account(card, card_settings: { treat_balance_as_available_credit: true })

    assert_response :success
    assert provider_account.reload.treat_balance_as_available_credit?
    assert_equal true, answer.dig("card_settings", "treat_balance_as_available_credit")
    assert_equal false, answer.dig("card_settings", "has_balance_sign")
  end

  test "a Sophtron sign that cannot be applied is a warning, as the rest is saved" do
    card = accounts(:credit_card)
    item = @admin.family.sophtron_items.create!(name: "Bank", user_id: "user", access_key: Base64.strict_encode64("key"))
    provider_account = item.sophtron_accounts.create!(name: "Card", account_id: "card", currency: "USD", balance: -25)
    AccountProvider.create!(account: card, provider: provider_account)
    Account.any_instance.stubs(:set_current_balance).returns(
      Account::CurrentBalanceManager::Result.new(success?: false, error: "anchor write failed")
    )

    change_account(card, name: "Renamed", card_settings: { balance_sign_override: "credit" })
    assert_response :success
    assert_equal "Renamed", card.reload.name
    assert_equal I18n.t("credit_cards.update.sophtron_balance_sign_error"), answer["warning"]
    assert_nil answer.dig("card_settings", "balance_sign_override")

    Account.any_instance.unstub(:set_current_balance)
    change_account(card, card_settings: { balance_sign_override: "credit" })
    assert_nil answer["warning"]
    assert_equal "credit", answer.dig("card_settings", "balance_sign_override")
  end

  test "refuses changes that are not valid and changes nothing" do
    [ { name: "" }, { balance: "x" }, { currency: "ABC" }, { subtype: "mortgage" } ].each do |invalid|
      change_account(notes: "Changed", **invalid)
      assert_api_error :unprocessable_entity, "validation_failed"
      assert_nil @account.reload.notes
    end
  end

  test "full control edits, the smaller shares do not" do
    %w[read_only read_write].each do |permission|
      change_account(name: "Renamed", key: key_for_share(@account, permission))
      assert_api_error :forbidden, "forbidden"
      assert_not_equal "Renamed", @account.reload.name
    end

    @member.update!(role: "guest")
    change_account(name: "Renamed", key: key_for_share(@account, "full_control"))
    assert_response :success
  end

  test "only the owner deletes" do
    %w[read_only read_write full_control].each do |permission|
      delete_account(key: key_for_share(@account, permission))
      assert_api_error :forbidden, "forbidden"
      assert @account.reload.active?
    end

    assert_enqueued_with(job: DestroyJob) { delete_account }
    assert_response :no_content
    assert @account.reload.pending_deletion?
  end

  test "a deletion that cannot be scheduled fails and leaves the account active" do
    [ RedisClient::CannotConnectError.new("Connection refused"), ActiveJob::EnqueueError.new("rejected") ].each do |error|
      DestroyJob.queue_adapter.stubs(:enqueue).raises(error)

      delete_account

      assert_api_error :service_unavailable, "deletion_failed"
      assert_equal "active", @account.reload.status
    end
  end

  test "a second deletion fails and leaves the first in place" do
    delete_account
    assert_response :no_content

    assert_no_enqueued_jobs(only: DestroyJob) { delete_account }

    assert_api_error :service_unavailable, "deletion_failed"
    assert_equal "pending_deletion", @account.reload.status
  end

  test "a connected account cannot be deleted" do
    delete_account(accounts(:connected))
    assert_api_error :unprocessable_entity, "validation_failed"
    assert_not accounts(:connected).reload.pending_deletion?
  end

  test "an account that is not shared, or another family's, is not found" do
    @account.account_shares.destroy_all
    [ create_api_key(@member), create_api_key(users(:empty)) ].each do |key|
      change_account(name: "Renamed", key: key)
      assert_api_error :not_found, "not_found"
      delete_account(key: key)
      assert_api_error :not_found, "not_found"
    end
  end

  test "a read-only key changes nothing" do
    key = create_api_key(@admin, "read", source: "mobile")
    assert_no_difference("Account.count") { create_account(account_type: "depository", name: "A", balance: "1", key: key) }
    assert_api_error :forbidden, "insufficient_scope"
    change_account(name: "Renamed", key: key)
    assert_api_error :forbidden, "insufficient_scope"
    delete_account(key: key)
    assert_api_error :forbidden, "insufficient_scope"
  end

  test "requires authentication" do
    post "/api/v1/accounts", params: { account: {} }, as: :json
    assert_response :unauthorized
  end

  private

    def answer
      JSON.parse(response.body)
    end

    def assert_details(expected, actual)
      expected.each do |name, submitted|
        shown = actual.fetch(name.to_s)
        shown = shown.to_d if submitted.is_a?(String) && submitted.match?(/\A[\d.]+\z/)
        submitted = submitted.to_d if shown.is_a?(BigDecimal)
        assert_equal submitted, shown, name
      end
    end

    def create_account(key: @api_key, **attributes)
      post "/api/v1/accounts", params: { account: attributes }, headers: api_headers(key), as: :json
    end

    def change_account(account = @account, key: @api_key, **attributes)
      patch "/api/v1/accounts/#{account.id}", params: { account: attributes }, headers: api_headers(key), as: :json
    end

    def delete_account(account = @account, key: @api_key)
      delete "/api/v1/accounts/#{account.id}", headers: api_headers(key)
    end
end
