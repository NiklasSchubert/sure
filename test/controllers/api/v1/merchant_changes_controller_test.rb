# frozen_string_literal: true

require "test_helper"

class Api::V1::MerchantChangesControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  JSON_KEYS = %w[color created_at has_uploaded_logo id logo_url name source type updated_at website_url].freeze

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @user.api_keys.active.destroy_all
    @headers = api_headers(create_api_key(@user, scopes: [ "read_write" ]))
    @read_only_headers = api_headers(create_api_key(@user, scopes: [ "read" ], source: "mobile"))

    @own = @family.merchants.create!(name: "Invented Shop", color: "#111111", website_url: "shop.example")
    @other = @family.merchants.create!(name: "Invented Store", color: "#222222")
    @shared = ProviderMerchant.create!(name: "Synced Shop", source: "plaid", website_url: "synced.example")
    @foreign = families(:empty).merchants.create!(name: "Foreign", color: "#333333")
    # On no transaction, so not in the list
    @unused = ProviderMerchant.create!(name: "Unused Shop", source: "plaid")

    @own_transaction = create_transaction(account: accounts(:depository), merchant: @own).transaction
    @shared_transaction = create_transaction(account: accounts(:depository), merchant: @shared).transaction
  end

  # List

  test "index carries what a client needs to edit a merchant" do
    get api_v1_merchants_url, headers: @read_only_headers

    assert_response :success
    listed = response.parsed_body.index_by { |merchant| merchant["id"] }
    assert_equal JSON_KEYS, listed[@own.id].keys.sort
    assert_equal [ "#111111", "shop.example", nil ], listed[@own.id].values_at("color", "website_url", "source")
    assert_equal [ nil, "synced.example", "plaid" ], listed[@shared.id].values_at("color", "website_url", "source")
    assert_not_includes listed.keys, @foreign.id
    assert_not_includes listed.keys, @unused.id
  end

  # Create

  test "create adds a merchant to the family" do
    assert_difference -> { @family.merchants.count }, 1 do
      add name: "New Shop", color: "#444444", website_url: "new.example"
    end

    assert_response :created
    body = response.parsed_body
    assert_equal JSON_KEYS, body.keys.sort
    assert_equal [ "New Shop", "#444444", "new.example", "FamilyMerchant" ], body.values_at("name", "color", "website_url", "type")
  end

  test "create picks a color when none is sent" do
    [ {}, { color: "" } ].each_with_index do |color, index|
      add name: "New Shop #{index}", **color

      assert_response :created
      assert_includes FamilyMerchant::COLORS, response.parsed_body["color"]
    end
  end

  test "create rejects invalid values" do
    [ { name: "" }, { color: "#444444" }, { name: @own.name }, { name: "New Shop", color: "red" },
      { name: "New Shop", color: 123456 }, { name: "New Shop", color: true } ].each do |attributes|
      assert_nothing_changed { add(**attributes) }
      assert_unprocessable
    end
  end

  test "create answers 422 when another request takes the name first" do
    FamilyMerchant.any_instance.stubs(:valid?).returns(true)

    assert_nothing_changed { add name: @own.name, color: "#444444" }
    assert_unprocessable
  end

  test "create answers 400 when the merchant is not an object with known fields" do
    [ "New Shop", [], {}, { unknown: "x" } ].each do |merchant|
      post api_v1_merchants_url, params: { merchant: merchant }, headers: @headers, as: :json
      assert_response :bad_request
    end
  end

  test "create still imports a CSV file and names it as missing otherwise" do
    csv = Rack::Test::UploadedFile.new(StringIO.new("name\nFrom File"), "text/csv", original_filename: "merchants.csv")
    post api_v1_merchants_url, params: { file: csv }, headers: @headers
    assert_response :created
    assert_equal 1, response.parsed_body["imported"]

    post api_v1_merchants_url, params: { name: "New Shop" }, headers: @headers, as: :json
    assert_response :unprocessable_entity
    assert_equal "missing_file", response.parsed_body["error"]
  end

  # Update

  test "update changes only what is sent" do
    change @own, name: "Renamed"

    assert_response :success
    assert_equal [ @own.id, "Renamed", "#111111", "shop.example" ],
                 response.parsed_body.values_at("id", "name", "color", "website_url")
    assert_equal @own, @own_transaction.reload.merchant

    change @own, color: "#444444", website_url: ""
    @own.reload
    assert_equal [ "Renamed", "#444444" ], [ @own.name, @own.color ]
    assert @own.website_url.blank?
  end

  test "update keeps the color when it is blank" do
    change @own, name: "Renamed", color: ""

    assert_response :success
    assert_equal "#111111", @own.reload.color
  end

  test "update gives the family its own copy of a provider merchant" do
    rule = create_rule_for(@shared)
    foreign_transaction = create_foreign_transaction(@shared)

    change @shared, name: "Our Shop", color: "#444444"

    assert_response :success
    copy = @shared_transaction.reload.merchant
    assert_equal [ copy.id, "FamilyMerchant" ], response.parsed_body.values_at("id", "type")
    assert_equal [ "Our Shop", "#444444", "synced.example" ], [ copy.name, copy.color, copy.website_url ]
    assert @shared_transaction.entry.user_modified?
    assert_equal copy.id, rule.reload.actions.first.value
    assert_equal "Synced Shop", @shared.reload.name
    assert_equal @shared, foreign_transaction.reload.merchant
  end

  test "update moves a provider merchant's transactions to the merchant that has the new name" do
    assert_no_difference "Merchant.count" do
      change @shared, name: @own.name
    end

    assert_response :success
    assert_equal @own.id, response.parsed_body["id"]
    assert_equal @own, @shared_transaction.reload.merchant
  end

  test "update leaves a provider merchant alone when only its color is sent" do
    assert_nothing_changed { change @shared, name: @shared.name, color: "#444444" }

    assert_response :success
    assert_equal @shared.id, response.parsed_body["id"]
  end

  test "update rejects invalid values" do
    [ { name: "" }, { color: "red" }, { color: 123456 }, { color: true } ].each do |attributes|
      [ @own, @shared ].each do |merchant|
        assert_nothing_changed { change merchant, **attributes }
        assert_unprocessable
      end
    end

    assert_nothing_changed { change @own, name: @other.name }
    assert_unprocessable
    assert_nothing_changed { change @shared, name: Merchant::NO_MERCHANT_FILTER_VALUE }
    assert_unprocessable
  end

  test "update answers 422 when another request takes the name first" do
    FamilyMerchant.any_instance.stubs(:valid?).returns(true)

    assert_nothing_changed { change @own, name: @other.name }
    assert_unprocessable
  end

  test "update undoes the copy when moving the transactions fails" do
    Rule.stubs(:replace_merchant_references!).raises(ActiveRecord::RecordInvalid.new(@own))

    assert_nothing_changed { change @shared, name: "Our Shop" }
    assert_unprocessable
  end

  test "update answers 400 without a merchant" do
    patch api_v1_merchant_url(@own), params: { name: "Renamed" }, headers: @headers, as: :json

    assert_response :bad_request
  end

  # Delete

  test "delete removes a family merchant with its recurring series and keeps the transactions" do
    series = create_series(@own)

    remove @own

    assert_response :no_content
    assert_not Merchant.exists?(@own.id)
    assert_not RecurringTransaction.exists?(series.id)
    assert_nil @own_transaction.reload.merchant_id
  end

  test "delete only takes a provider merchant off the family's transactions" do
    series = create_series(@shared)
    foreign_transaction = create_foreign_transaction(@shared)

    remove @shared

    assert_response :no_content
    assert Merchant.exists?(@shared.id)
    assert_nil @shared_transaction.reload.merchant_id
    assert @shared_transaction.entry.user_modified?
    assert_equal @shared, foreign_transaction.reload.merchant
    assert_equal @shared, series.reload.merchant
    assert FamilyMerchantAssociation.recently_unlinked.exists?(family: @family, merchant: @shared)
  end

  test "delete changes nothing when it fails" do
    create_series(@own)
    # Both fail after the transactions have lost their merchant
    RecurringTransaction.any_instance.stubs(:destroy!).raises(ActiveRecord::RecordNotDestroyed.new("cannot destroy", @own))
    FamilyMerchantAssociation.any_instance.stubs(:update!).raises(ActiveRecord::RecordInvalid.new(@shared))

    [ @own, @shared ].each do |merchant|
      assert_nothing_changed { remove merchant }
      assert_unprocessable
    end
  end

  test "delete answers 422 when another request uses the merchant meanwhile" do
    FamilyMerchant.any_instance.stubs(:destroy!).raises(ActiveRecord::InvalidForeignKey.new)

    assert_nothing_changed { remove @own }
    assert_unprocessable
  end

  # Merge

  test "merge moves transactions, bills and rules to the target" do
    rule = create_rule_for(@own)
    series = [ create_series(@own, amount: 1), create_series(@shared, amount: 2), create_series(@other, amount: 3) ]
    payment = pay(series.first)

    merge target: @other, sources: [ @own, @shared ]

    assert_response :success
    assert_equal @other.id, response.parsed_body["id"]
    [ @own_transaction, @shared_transaction ].each do |transaction|
      assert_equal @other, transaction.reload.merchant
      assert transaction.entry.user_modified?
    end
    assert_equal @other.id, rule.reload.actions.first.value

    assert_not Merchant.exists?(@own.id)
    assert Merchant.exists?(@shared.id)
    assert_equal [ @other ], series.map { |moved| moved.reload.merchant }.uniq
    assert_equal series.first, payment.reload.recurring_occurrence.recurring_transaction
  end

  test "merge names the bill two of the merchants have and changes nothing" do
    create_series(@other)
    create_series(@own, name: "Streaming")

    assert_nothing_changed { merge target: @other, sources: [ @shared, @own ] }

    assert_response :unprocessable_entity
    body = response.parsed_body
    assert_equal "recurring_series_conflict", body["error"]
    assert_includes body["message"], "Streaming"
    assert_equal [ body["message"] ], body["errors"]
  end

  test "merge accepts a provider merchant as target" do
    merge target: @shared, sources: [ @own ]

    assert_response :success
    assert_equal @shared, @own_transaction.reload.merchant
  end

  test "merge changes nothing when any id is unknown or foreign" do
    [ SecureRandom.uuid, "not-a-uuid", @foreign.id, @unused.id, { id: @own.id }, [ @own.id ] ].each do |bad_id|
      assert_nothing_changed { merge_ids @other.id, [ @own.id, bad_id ] }
      assert_unprocessable

      assert_nothing_changed { merge_ids bad_id, [ @shared.id ] }
      assert_unprocessable
    end
  end

  test "merge takes a source sent twice as one" do
    assert_difference "Merchant.count", -1 do
      merge_ids @other.id, [ @own.id, @own.id, @own.id.upcase ]
    end
    assert_response :success
  end

  test "merge needs sources and a target outside of them" do
    [ nil, [], [ @other.id ], [ @own.id, @other.id ] ].each do |source_ids|
      assert_nothing_changed { merge_ids @other.id, source_ids }
      assert_unprocessable
    end

    merge_ids nil, [ @own.id ]
    assert_unprocessable
  end

  test "merge undoes the sources before the one that fails" do
    create_series(@own)
    create_rule_for(@own)

    [
      ActiveRecord::RecordNotDestroyed.new("cannot destroy", @own),
      ActiveRecord::RecordNotFound.new,
      ActiveRecord::InvalidForeignKey.new
    ].each do |error|
      Rule.stubs(:replace_merchant_references!).raises(error)
      assert_nothing_changed { merge target: @other, sources: [ @own, @shared ] }
      assert_unprocessable
    end
  end

  # Access

  # Clients take a 404 without the not_found code for a server lacking the endpoint.
  test "answers 404 with the not_found code for merchants the list does not contain" do
    [ SecureRandom.uuid, "not-a-uuid", @foreign.id, @unused.id ].each do |id|
      assert_nothing_changed do
        patch api_v1_merchant_url(id), params: { merchant: { name: "Taken over" } }, headers: @headers, as: :json
        assert_not_found
        delete api_v1_merchant_url(id), headers: @headers
        assert_not_found
      end
    end
  end

  test "a provider merchant used only in accounts the user cannot see is unknown" do
    member = users(:family_member)
    hidden_account = @family.accounts.where.not(id: @family.accounts.accessible_by(member).select(:id)).first!
    create_transaction(account: hidden_account, merchant: @unused)
    member_headers = api_headers(create_api_key(member, scopes: [ "read_write" ]))

    assert_nothing_changed do
      remove @unused, headers: member_headers
      assert_not_found
      merge target: @other, sources: [ @unused ], headers: member_headers
      assert_unprocessable
    end
  end

  test "read-only keys cannot write" do
    assert_every_write_forbidden(@read_only_headers, "insufficient_scope")
  end

  test "guests cannot write" do
    guest_headers = api_headers(create_api_key(family_guest, scopes: [ "read_write" ]))

    assert_every_write_forbidden(guest_headers, "forbidden")
  end

  test "requires authentication" do
    get api_v1_merchants_url
    assert_response :unauthorized
    add name: "New Shop", headers: {}
    assert_response :unauthorized
    change @own, name: "Renamed", headers: {}
    assert_response :unauthorized
    remove @own, headers: {}
    assert_response :unauthorized
    merge target: @other, sources: [ @own ], headers: {}
    assert_response :unauthorized
  end

  private

    def add(headers: @headers, **attributes)
      post api_v1_merchants_url, params: { merchant: attributes }, headers: headers, as: :json
    end

    def change(merchant, headers: @headers, **attributes)
      patch api_v1_merchant_url(merchant), params: { merchant: attributes }, headers: headers, as: :json
    end

    def remove(merchant, headers: @headers)
      delete api_v1_merchant_url(merchant), headers: headers
    end

    def merge(target:, sources:, headers: @headers)
      merge_ids(target.id, sources.map(&:id), headers: headers)
    end

    def merge_ids(target_id, source_ids, headers: @headers)
      post merge_api_v1_merchants_url, params: { target_id: target_id, source_ids: source_ids }, headers: headers, as: :json
    end

    def assert_every_write_forbidden(headers, error)
      assert_nothing_changed do
        [
          -> { add name: "New Shop", headers: headers },
          -> { change @own, name: "Renamed", headers: headers },
          -> { remove @own, headers: headers },
          -> { merge target: @other, sources: [ @own ], headers: headers }
        ].each do |write|
          write.call
          assert_response :forbidden
          assert_equal error, response.parsed_body["error"]
        end
      end
    end

    def assert_unprocessable
      assert_response :unprocessable_entity
      body = response.parsed_body
      assert_equal "unprocessable_entity", body["error"]
      assert_equal body["errors"].join(", "), body["message"]
      assert body["message"].present?
    end

    def assert_not_found
      assert_response :not_found
      assert_equal "not_found", response.parsed_body["error"]
    end

    def assert_nothing_changed(&block)
      state = lambda do
        [
          Merchant.order(:id).pluck(:id, :name, :color, :website_url),
          Transaction.order(:id).pluck(:id, :merchant_id),
          Entry.where(user_modified: true).count,
          RecurringTransaction.order(:id).pluck(:id, :merchant_id),
          Rule::Action.order(:id).pluck(:id, :value),
          FamilyMerchantAssociation.count
        ]
      end
      assert_no_changes(state, &block)
    end

    def create_series(merchant, amount: 42, **attributes)
      @family.recurring_transactions.create!(
        account: accounts(:depository), merchant: merchant, amount: amount, currency: "USD", expected_day_of_month: 3,
        next_expected_date: 1.month.from_now.to_date, last_occurrence_date: Date.current, status: "active", occurrence_count: 2, **attributes
      )
    end

    def pay(series)
      occurrence = series.recurring_occurrences.first!
      RecurringTransaction::Allocator.new(occurrence).mark_paid!
      occurrence.allocations.confirmed.first!
    end

    def create_rule_for(merchant)
      rule = @family.rules.build(resource_type: "transaction")
      rule.conditions.build(condition_type: "transaction_name", operator: "like", value: "shop")
      rule.actions.build(action_type: "set_transaction_merchant", value: merchant.id)
      rule.save!
      rule
    end

    def create_foreign_transaction(merchant)
      account = families(:empty).accounts.create!(name: "Foreign", balance: 0, currency: "USD", accountable: Depository.new)
      create_transaction(account: account, merchant: merchant).transaction
    end

    def create_api_key(user, scopes:, source: "web")
      api_key = ApiKey.create!(user: user, name: "Test #{scopes.first} key", scopes: scopes, source: source,
                               display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end
end
