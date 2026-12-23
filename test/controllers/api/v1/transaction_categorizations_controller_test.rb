# frozen_string_literal: true

require "test_helper"

class Api::V1::TransactionCategorizationsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper
  include ActiveJob::TestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = accounts(:depository)
    @category = categories(:food_and_drink)
    @family.accounts.each { |account| account.entries.delete_all }

    @api_key = create_key(@user, "read_write")
    @read_only_api_key = create_key(@user, "read", source: "mobile")
  end

  # SHOW

  test "lists the groups in the web's order with their totals" do
    create_transaction(account: @account, name: "Payroll", amount: -500)
    create_transaction(account: @account, name: "Bakery", amount: 3.5, date: 2.days.ago.to_date)
    create_transaction(account: @account, name: "Bakery", amount: 4)
    create_transaction(account: @account, name: "Bakery", amount: 1500, currency: "JPY", date: 1.day.ago.to_date)

    body = get_groups(key: @read_only_api_key)
    assert_response :success

    assert_equal 4, body["uncategorized_count"]
    assert_equal false, body["has_more"]
    assert_equal true, body["can_create_rules"]
    assert_equal %w[Bakery Payroll], body["groups"].pluck("name")
    assert_equal %w[expense income], body["groups"].pluck("transaction_type")

    bakery, payroll = body["groups"]
    assert_equal "Bakery", bakery["grouping_key"]
    assert_equal 3, bakery["transactions_count"]
    assert_equal({ "JPY" => 1500, "USD" => 750 }, bakery["totals"].to_h { |total| total.values_at("currency", "amount_cents") })
    assert_equal [ 400, 1500, 350 ], bakery["transactions"].pluck("amount_cents")
    assert_equal @account.name, bakery["transactions"].first.dig("account", "name")
    assert_equal [ 50_000 ], payroll["totals"].pluck("amount_cents")
    assert_equal [ -50_000 ], payroll["transactions"].pluck("amount_cents")
  end

  test "scales totals by the currency's own minor units" do
    { "HUF" => 1500, "JPY" => 1500, "KWD" => 1_500_000 }.each do |currency, cents|
      create_transaction(account: @account, name: currency, amount: 1500, currency: currency)

      group = get_groups["groups"].find { |candidate| candidate["name"] == currency }
      assert_equal [ cents ], group["totals"].pluck("amount_cents"), currency
      assert_equal [ cents ], group["transactions"].pluck("amount_cents"), currency
    end
  end

  test "pages the groups" do
    %w[A B C].each { |name| create_transaction(account: @account, name: name) }

    first = get_groups(params: { limit: 2 })
    assert_equal %w[A B], first["groups"].pluck("name")
    assert_equal true, first["has_more"]

    rest = get_groups(params: { limit: 2, offset: 2 })
    assert_equal %w[C], rest["groups"].pluck("name")
    assert_equal false, rest["has_more"]
  end

  test "falls back to the usual page for a malformed one" do
    %w[A B].each { |name| create_transaction(account: @account, name: name) }

    [ { limit: [ "1" ] }, { limit: { a: 1 } }, { offset: { a: 1 } }, { offset: "x" }, { offset: "-3" } ].each do |params|
      assert_equal %w[A B], get_groups(params: params)["groups"].pluck("name"), params
      assert_response :success
    end

    assert_empty get_groups(params: { offset: "9" * 40 })["groups"]
    assert_response :success
    assert_equal 2, get_groups(params: { limit: "9" * 40 })["groups"].size
  end

  test "shows only part of a very large group" do
    with_transactions_limit(2) do
      3.times { create_transaction(account: @account, name: "Bakery", amount: 10) }

      group = get_groups["groups"].first
      assert_equal 2, group["transactions"].size
      assert_equal 3, group["transactions_count"]
      assert_equal [ 3000 ], group["totals"].pluck("amount_cents")
    end
  end

  test "loads the groups without a query for each transaction or group" do
    create_transaction(account: @account, name: "Bakery")
    create_transaction(account: accounts(:credit_card), name: "Kiosk")
    get_groups
    few = count_queries { get_groups }
    5.times { |index| create_transaction(account: @account, name: "Shop #{index}") }
    5.times { create_transaction(account: accounts(:credit_card), name: "Bakery") }

    assert_equal few, count_queries { get_groups }
    assert_equal 7, JSON.parse(response.body)["groups"].size
  end

  test "names the categories used last" do
    @family.categories.update_all(last_used_at: nil)
    categories(:income).update!(last_used_at: 2.days.ago)
    @category.update!(last_used_at: 1.day.ago)

    assert_equal [ @category.id, categories(:income).id ], get_groups["recent_category_ids"]
  end

  test "lists only transactions the user may annotate" do
    shared = create_transaction(account: @account, name: "Shared")
    create_transaction(account: accounts(:credit_card), name: "Read-only")
    create_transaction(account: accounts(:investment), name: "Not shared")
    create_transaction(account: @account, name: "Categorized", category: @category)

    body = get_groups(key: create_key(users(:family_member), "read_write"))
    assert_equal [ shared.entryable_id ], shown_ids(body)
    assert_equal 1, body["uncategorized_count"]

    assert_empty get_groups(key: create_key(users(:empty), "read_write"))["groups"]
  end

  test "tells guests that they cannot create rules" do
    @user.update_columns(role: "guest")

    assert_equal false, get_groups["can_create_rules"]
  end

  # MATCHES

  test "previews what a rule text matches" do
    prime = create_transaction(account: @account, name: "Amazon Prime")
    create_transaction(account: @account, name: "Refund Amazon", amount: -5)
    create_transaction(account: @account, name: "Bakery")

    get_matches({ grouping_key: " amazon ", transaction_type: "expense" })
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal "amazon", body["grouping_key"]
    assert_equal [ prime.entryable_id ], body["transactions"].pluck("id")
  end

  test "does not preview transactions of a read-only share or another family" do
    create_transaction(account: accounts(:credit_card), name: "Amazon")

    [ users(:family_member), users(:empty) ].each do |user|
      get_matches({ grouping_key: "Amazon", transaction_type: "expense" }, key: create_key(user, "read_write"))
      assert_equal 0, JSON.parse(response.body)["transactions_count"]
    end
  end

  test "refuses a preview without a usable text or type" do
    [
      { transaction_type: "expense" },
      { grouping_key: " ", transaction_type: "expense" },
      { grouping_key: "bad\0name", transaction_type: "expense" },
      { grouping_key: "Amazon", transaction_type: "transfer" }
    ].each do |params|
      get_matches(params)
      assert_error :unprocessable_entity, "validation_failed"
    end
  end

  # CREATE

  test "categorizes the chosen transactions like the web" do
    chosen = create_transaction(account: @account, name: "Bakery")
    other = create_transaction(account: @account, name: "Bakery")

    assert_no_difference "Rule.count" do
      categorize([ chosen ])
    end
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal [ chosen.entryable_id ], body["categorized_transaction_ids"]
    assert_empty body["skipped_transaction_ids"]
    assert_equal 1, body["uncategorized_count"]
    assert_nil body["rule"]
    assert_equal false, body["rule_failed"]
    assert body["undo_token"].present?
    assert_equal @category, chosen.transaction.reload.category
    assert chosen.transaction.locked?(:category_id)
    assert chosen.reload.user_modified?
    assert_nil other.transaction.reload.category
  end

  test "creates the web's rule on request" do
    entry = create_transaction(account: @account, name: "Bakery")

    assert_difference "@family.rules.count", 1 do
      categorize([ entry ], create_rule: true, grouping_key: "Bakery", transaction_type: "expense")
    end

    rule = @family.rules.find(JSON.parse(response.body).dig("rule", "id"))
    assert rule.active?
    assert_equal [ [ "transaction_name", "like", "Bakery" ], [ "transaction_type", "=", "expense" ] ],
      rule.conditions.map { |condition| [ condition.condition_type, condition.operator, condition.value ] }.sort
    assert_equal [ [ "set_transaction_category", @category.id ] ], rule.actions.map { |action| [ action.action_type, action.value ] }
  end

  test "keeps the categories when the rule cannot be created" do
    entry = create_transaction(account: @account, name: "Bakery")
    Rule.stubs(:create_from_grouping).returns(nil)

    categorize([ entry ], create_rule: true, grouping_key: "Bakery", transaction_type: "expense")
    assert_response :success

    assert_equal true, JSON.parse(response.body)["rule_failed"]
    assert_equal @category, entry.transaction.reload.category
  end

  test "a deadlock while creating the rule does not deny the saved categories" do
    entry = create_transaction(account: @account, name: "Bakery")
    Rule.any_instance.stubs(:save!).raises(ActiveRecord::Deadlocked)

    categorize([ entry ], create_rule: true, grouping_key: "Bakery", transaction_type: "expense")
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal true, body["rule_failed"]
    assert_equal [ entry.entryable_id ], body["categorized_transaction_ids"]
    undo(body["undo_token"])
    assert_nil entry.transaction.reload.category
  end

  test "leaves a transaction alone that got a category since the group was loaded" do
    categorized = create_transaction(account: @account, name: "Bakery")
    deleted = create_transaction(account: @account, name: "Bakery")
    open = create_transaction(account: @account, name: "Bakery")
    assert_equal 3, get_groups["groups"].first["transactions_count"]
    categorized.transaction.update!(category: categories(:income))
    deleted.destroy!

    categorize([ categorized, deleted, open ])
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal [ open.entryable_id ], body["categorized_transaction_ids"]
    assert_equal [ categorized, deleted ].map(&:entryable_id).sort, body["skipped_transaction_ids"].sort
    assert_equal categories(:income), categorized.transaction.reload.category
  end

  test "creates no rule when there was nothing left to categorize" do
    entry = create_transaction(account: @account, name: "Bakery", category: categories(:income))

    assert_no_difference "Rule.count" do
      categorize([ entry ], create_rule: true, grouping_key: "Bakery", transaction_type: "expense")
    end
    assert_response :success

    body = JSON.parse(response.body)
    assert_nil body["undo_token"]
    assert_equal false, body["rule_failed"]
  end

  test "skips transactions of a read-only share, an unshared account or another family" do
    read_only = create_transaction(account: accounts(:credit_card), name: "Bakery")
    unshared = create_transaction(account: accounts(:investment), name: "Bakery")

    categorize([ read_only, unshared ], key: create_key(users(:family_member), "read_write"))
    assert_response :success
    assert_empty JSON.parse(response.body)["categorized_transaction_ids"]

    foreign_category = families(:empty).categories.create!(name: "Foreign", color: "#e99537", lucide_icon: "shapes")
    categorize([ read_only, unshared ], category: foreign_category, key: create_key(users(:empty), "read_write"))
    assert_response :success
    assert_equal 2, JSON.parse(response.body)["skipped_transaction_ids"].size

    assert_nil read_only.transaction.reload.category
    assert_nil unshared.transaction.reload.category
  end

  test "categorizes in an account shared for annotating" do
    accounts(:credit_card).account_shares.find_by!(user: users(:family_member)).update!(permission: "read_write")
    entry = create_transaction(account: accounts(:credit_card), name: "Bakery")

    categorize([ entry ], key: create_key(users(:family_member), "read_write"))

    assert_equal @category, entry.transaction.reload.category
  end

  test "refuses a category of another family" do
    entry = create_transaction(account: @account, name: "Bakery")
    foreign = families(:empty).categories.create!(name: "Foreign", color: "#e99537", lucide_icon: "shapes")

    categorize([ entry ], category: foreign)

    assert_error :unprocessable_entity, "validation_failed"
    assert_nil entry.transaction.reload.category
  end

  test "refuses a guest's rule before changing anything" do
    entry = create_transaction(account: @account, name: "Bakery")
    @user.update_columns(role: "guest")

    assert_no_difference "Rule.count" do
      categorize([ entry ], create_rule: true, grouping_key: "Bakery", transaction_type: "expense")
    end
    assert_error :forbidden, "forbidden"
    assert_nil entry.transaction.reload.category

    categorize([ entry ])
    assert_response :success
    assert_equal @category, entry.transaction.reload.category
  end

  test "refuses invalid input" do
    entry = create_transaction(account: @account, name: "Bakery")
    valid = { category_id: @category.id, transaction_ids: [ entry.entryable_id ] }

    [
      valid.merge(transaction_ids: []),
      valid.merge(transaction_ids: [ "nonsense" ]),
      valid.merge(transaction_ids: Array.new(101) { SecureRandom.uuid }),
      valid.merge(category_id: "nonsense"),
      valid.merge(create_rule: true, transaction_type: "expense"),
      valid.merge(create_rule: true, grouping_key: "bad\0name", transaction_type: "expense"),
      valid.merge(create_rule: true, grouping_key: "Bakery")
    ].each do |categorization|
      post_categorization(categorization)
      assert_error :unprocessable_entity, "validation_failed"
    end

    [ {}, { categorization: "text" }, { categorization: [ "text" ] }, { categorization: nil } ].each do |params|
      post api_v1_transaction_categorization_url, params: params, headers: api_headers(@api_key), as: :json
      assert_error :bad_request, "bad_request"
    end
    assert_nil entry.transaction.reload.category
  end

  test "changes nothing when one transaction fails" do
    entries = Array.new(3) { create_transaction(account: @account, name: "Bakery") }
    Entry.any_instance.stubs(:mark_user_modified!).returns(true).then.returns(true).then.raises(ActiveRecord::RecordInvalid)

    assert_no_difference "Rule.count" do
      categorize(entries, create_rule: true, grouping_key: "Bakery", transaction_type: "expense")
    end

    assert_error :unprocessable_entity, "categorize_failed"
    assert entries.none? { |entry| entry.transaction.reload.category }
  end

  test "runs the rules set to apply immediately on what it changed" do
    @family.rules.create!(
      resource_type: "transaction", active: true, apply_immediately: true,
      conditions: [ Rule::Condition.new(condition_type: "transaction_name", operator: "like", value: "Bakery") ],
      actions: [ Rule::Action.new(action_type: "set_transaction_tags", value: tags(:one).id) ]
    )
    entry = create_transaction(account: @account, name: "Bakery")
    done = create_transaction(account: @account, name: "Bakery", category: @category)

    assert_enqueued_with(job: ApplyImmediateRulesJob, args: [ @family, { transaction_ids: [ entry.entryable_id ] } ]) do
      categorize([ entry, done ])
    end
  end

  # UNDO

  test "undo gives the transactions back without category and deletes the rule" do
    entry = create_transaction(account: @account, name: "Bakery")
    categorize([ entry ], create_rule: true, grouping_key: "Bakery", transaction_type: "expense")

    assert_difference "@family.rules.count", -1 do
      undo(JSON.parse(response.body)["undo_token"])
    end
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal [ entry.entryable_id ], body["restored_transaction_ids"]
    assert_empty body["skipped_transaction_ids"]
    assert_equal false, body["rule_kept"]
    assert_equal false, body["rule_had_run"]
    assert_equal 1, body["uncategorized_count"]
    assert_nil entry.transaction.reload.category
    assert_not entry.reload.user_modified?
  end

  test "a repeated undo restores nothing more" do
    entry = create_transaction(account: @account, name: "Bakery")
    categorize([ entry ])
    token = JSON.parse(response.body)["undo_token"]
    undo(token)
    undo(token)

    assert_response :success
    assert_empty JSON.parse(response.body)["restored_transaction_ids"]
  end

  test "undo needs the permission to annotate at that moment" do
    member = users(:family_member)
    share = accounts(:credit_card).account_shares.find_by!(user: member)
    share.update!(permission: "read_write")
    key = create_key(member, "read_write")
    entry = create_transaction(account: accounts(:credit_card), name: "Bakery")
    categorize([ entry ], key: key)
    token = JSON.parse(response.body)["undo_token"]

    share.update!(permission: "read_only")
    undo(token, key: key)

    assert_equal [ entry.entryable_id ], JSON.parse(response.body)["skipped_transaction_ids"]
    assert_equal @category, entry.transaction.reload.category
  end

  test "undo refuses tokens of others and nonsense" do
    entry = create_transaction(account: @account, name: "Bakery")
    categorize([ entry ])
    token = JSON.parse(response.body)["undo_token"]

    undo(token, key: create_key(users(:family_member), "read_write"))
    assert_error :unprocessable_entity, "undo_expired"
    undo(nil)
    assert_error :unprocessable_entity, "undo_expired"
    assert_equal @category, entry.transaction.reload.category
  end

  # ACCESS

  test "a read-only key changes nothing" do
    entry = create_transaction(account: @account, name: "Bakery")
    categorize([ entry ], key: @read_only_api_key)
    assert_error :forbidden, "insufficient_scope"

    categorize([ entry ])
    undo(JSON.parse(response.body)["undo_token"], key: @read_only_api_key)
    assert_error :forbidden, "insufficient_scope"
    assert_equal @category, entry.transaction.reload.category
  end

  test "requires authentication" do
    get api_v1_transaction_categorization_url
    assert_response :unauthorized
    post api_v1_transaction_categorization_url
    assert_response :unauthorized
  end

  private

    def create_key(user, scope, source: "web")
      user.api_keys.active.where(source: source).destroy_all
      ApiKey.create!(
        user: user, name: "Test #{scope}", scopes: [ scope ], source: source,
        display_key: "test_#{SecureRandom.hex(8)}"
      ).tap { |key| Redis.new.del("api_rate_limit:#{key.id}") }
    end

    def get_groups(key: @api_key, params: {})
      get api_v1_transaction_categorization_url, params: params, headers: api_headers(key)
      JSON.parse(response.body)
    end

    def get_matches(params, key: @api_key)
      get matches_api_v1_transaction_categorization_url, params: params, headers: api_headers(key)
    end

    def categorize(entries, category: @category, key: @api_key, **options)
      post_categorization({ category_id: category.id, transaction_ids: entries.map(&:entryable_id), **options }, key: key)
    end

    def post_categorization(categorization, key: @api_key)
      post api_v1_transaction_categorization_url,
        params: { categorization: categorization }, headers: api_headers(key), as: :json
    end

    def undo(token, key: @api_key)
      post undo_api_v1_transaction_categorization_url, params: { undo_token: token }, headers: api_headers(key), as: :json
    end

    def shown_ids(body)
      body["groups"].flat_map { |group| group["transactions"].pluck("id") }
    end

    def with_transactions_limit(limit)
      controller = Api::V1::TransactionCategorizationsController
      original = controller::MAX_TRANSACTIONS
      silence_warnings { controller.const_set(:MAX_TRANSACTIONS, limit) }
      yield
    ensure
      silence_warnings { controller.const_set(:MAX_TRANSACTIONS, original) }
    end

    def assert_error(status, code)
      assert_response status
      body = JSON.parse(response.body)
      assert_equal code, body["error"]
      assert body["message"].present?
    end

    def count_queries
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
      count
    end
end
