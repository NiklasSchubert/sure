# frozen_string_literal: true

require "test_helper"

class Api::V1::RecurringPaymentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 6, 15, 12)

    @user = users(:family_admin)
    enable_preview_features(@user)
    @family = @user.family
    @account = accounts(:depository)
    @account.update!(owner: @user)
    @category = @family.categories.create!(name: "Streaming", color: "#e99537", lucide_icon: "shapes")
    @series = recurring_transactions(:netflix_subscription)
    @series.update!(category: @category)
    @family.recurring_occurrences.destroy_all
    @occurrence = occurrence_due(Date.new(2026, 6, 16))
    @entry = charge(15.99)

    @user.api_keys.active.destroy_all
    @api_key = create_api_key(@user, scopes: [ "read_write" ])
    @read_only_api_key = create_api_key(@user, scopes: [ "read" ], source: "mobile")
  end

  test "linking a transaction pays, closes and categorizes" do
    link(@entry)

    assert_response :created
    body = json_body
    payment = body["payments"].sole
    assert_equal [ "paid", 1599, 0 ], body.values_at("state", "paid_amount_cents", "remaining_amount_cents")
    assert_equal body["recorded_payment_id"], payment["id"]
    assert_equal [ "confirmed", "2026-06-14", "$15.99", 1599, true ],
                 payment.values_at("state", "paid_on", "amount", "amount_cents", "linked")
    assert_equal [ @entry.entryable_id, "Netflix", "2026-06-14", 1599, "USD", 100 ],
                 payment["transaction"].values_at("id", "name", "date", "amount_cents", "currency", "minor_unit_conversion")
    assert_equal @account.name, payment.dig("transaction", "account", "name")
    assert_equal @category, @entry.transaction.reload.category
  end

  test "linking part of a transaction leaves the rest to pay" do
    link(@entry, amount: "5.5", paid_on: "2026-06-10")

    assert_response :created
    assert_equal [ "partial", 550, 1049 ], json_body.values_at("state", "paid_amount_cents", "remaining_amount_cents")
    assert_equal "2026-06-10", json_body["payments"].sole["paid_on"]
  end

  test "records a payment without a transaction" do
    pay(amount: "5", paid_on: "2026-06-10")

    assert_response :created
    payment = json_body["payments"].sole
    assert_equal [ "confirmed", "2026-06-10", 500, false, nil ],
                 payment.values_at("state", "paid_on", "amount_cents", "linked", "transaction")
    assert_equal "user_created", RecurringAllocation.find(payment["id"]).source
  end

  test "scales payments by the currency's own factor" do
    { "HUF" => [ 8000, 8000 ], "JPY" => [ 500, 500 ], "KWD" => [ "1.234", 1234 ] }.each do |currency, (amount, cents)|
      occurrence = occurrence_due(Date.new(2026, 6, 17), series: bill(currency: currency))
      pay(amount: amount, occurrence: occurrence)

      assert_response :created
      assert_equal cents, json_body["payments"].sole["amount_cents"], currency
    end
  end

  test "a payment in another currency carries both amounts" do
    foreign = charge(20, currency: "EUR")
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: foreign.date, rate: 0.5)

    link(foreign)

    assert_response :created
    payment = json_body["payments"].sole
    assert_equal 1000, payment["amount_cents"]
    assert_equal [ 2000, "EUR" ], payment["transaction"].values_at("amount_cents", "currency")
  end

  test "names each reason the transaction cannot pay" do
    other = occurrence_due(Date.new(2026, 7, 16))
    split = charge(30, name: "Bundle")
    child, = split.split!([ { name: "Part", amount: 10 }, { name: "Rest", amount: 20 } ])
    RecurringTransaction::Allocator.new(other).allocate!(entry: split, amount: 5)
    used_up = charge(4)
    RecurringTransaction::Allocator.new(other).allocate!(entry: used_up)
    linked = charge(3)
    RecurringTransaction::Allocator.new(@occurrence).allocate!(entry: linked)
    unconvertible = charge(9, currency: "EUR")
    ExchangeRate.stubs(:find_or_fetch_rate).returns(nil)

    {
      "entry_exhausted" => { entry: used_up },
      "already_allocated" => { entry: linked },
      "split_counterpart_allocated" => { entry: child },
      "missing_rate" => { entry: unconvertible },
      "over_allocation" => { entry: @entry, amount: 17 }
    }.each do |code, refused|
      assert_no_difference -> { RecurringAllocation.count }, code do
        link(refused[:entry], **refused.except(:entry))
      end
      assert_response :unprocessable_entity, code
      assert_equal code, json_body["error"]
      assert_equal I18n.t("recurring_allocations.#{code}"), json_body["message"]
    end
  end

  test "rejects what is not a payment" do
    [
      {},
      { amount: "0" }, { amount: "-5" }, { amount: "abc" }, { amount: "NaN" }, { amount: "1e30" }, { amount: "0.00001" },
      { amount: [ "5" ] }, { amount: { value: 5 } },
      { amount: "5", paid_on: "soon" }, { amount: "5", paid_on: "2026-02-30" }, { amount: "5", paid_on: [ "2026-06-10" ] }
    ].each do |invalid|
      pay(**invalid)

      assert_response :unprocessable_entity, "for #{invalid}"
      assert_equal "validation_failed", json_body["error"], "for #{invalid}"
    end
    assert_empty @occurrence.reload.allocations
  end

  test "does not find transactions the user cannot see" do
    hidden = accounts(:credit_card).tap { |account| account.update!(owner: create_member) }
    hidden.account_shares.destroy_all
    foreign = families(:empty).accounts.create!(name: "Theirs", balance: 0, currency: "USD", accountable: Depository.new)

    [ charge(15.99, account: hidden).entryable_id, charge(15.99, account: foreign).entryable_id,
      SecureRandom.uuid, "not-a-uuid", [ "x" ] ].each do |transaction_id|
      pay(transaction_id: transaction_id)

      assert_response :unprocessable_entity
      assert_equal "transaction_not_found", json_body["error"]
    end
    assert_empty @occurrence.reload.allocations
  end

  test "a closed bill takes no further payment" do
    @occurrence.skip!

    link(@entry)

    assert_response :unprocessable_entity
    assert_equal "invalid_state", json_body["error"]
    assert_empty @occurrence.reload.allocations
  end

  test "a failure while closing keeps neither payment nor category" do
    RecurringOccurrence.any_instance.stubs(:close!).raises(ActiveRecord::RecordInvalid.new(@occurrence))

    link(@entry)

    assert_response :unprocessable_entity
    assert_empty @occurrence.reload.allocations
    assert_nil @occurrence.expected_amount
    assert_nil @entry.transaction.reload.category
  end

  test "unlinking reopens a bill its payments had closed" do
    payment = RecurringTransaction::Allocator.new(@occurrence).allocate!(entry: @entry, categorize: true)
    assert @occurrence.reload.paid?

    delete api_v1_recurring_payment_url(payment), headers: api_headers(@api_key)

    assert_response :success
    assert_equal [ "due", 0, 1599, [] ],
                 json_body.values_at("state", "paid_amount_cents", "remaining_amount_cents", "payments")
    assert_equal @category, @entry.transaction.reload.category
  end

  test "unlinking keeps a bill closed that the user marked paid" do
    RecurringTransaction::Allocator.new(@occurrence).mark_paid!

    delete api_v1_recurring_payment_url(@occurrence.allocations.sole), headers: api_headers(@api_key)

    assert_response :success
    assert_equal [ "paid", 0, [] ], json_body.values_at("state", "paid_amount_cents", "payments")
  end

  test "a bill reopened with its payment can be paid again once that is unlinked" do
    RecurringTransaction::Allocator.new(@occurrence).mark_paid!
    post reopen_api_v1_recurring_occurrence_url(@occurrence), headers: api_headers(@api_key)
    assert_equal 0, json_body["remaining_amount_cents"]

    delete api_v1_recurring_payment_url(json_body["payments"].sole["id"]), headers: api_headers(@api_key)

    assert_equal [ "due", 1599 ], json_body.values_at("state", "remaining_amount_cents")
  end

  test "confirming a suggestion pays and categorizes" do
    suggestion = suggest(@entry)

    post confirm_api_v1_recurring_payment_url(suggestion), headers: api_headers(@api_key)

    assert_response :success
    assert_equal "paid", json_body["state"]
    assert_equal "confirmed", json_body["payments"].sole["state"]
    assert_equal @category, @entry.transaction.reload.category
  end

  test "rejecting a suggestion never offers the transaction again" do
    suggestion = suggest(@entry)

    post reject_api_v1_recurring_payment_url(suggestion), headers: api_headers(@api_key)

    assert_response :success
    assert_equal [ "due", [] ], json_body.values_at("state", "payments")
    assert RecurringMatchRejection.exists?(recurring_transaction: @series, entry: @entry)
    assert_nil @entry.transaction.reload.category
  end

  test "a confirmed payment is neither confirmed nor rejected again" do
    payment = RecurringTransaction::Allocator.new(@occurrence).allocate!(entry: @entry)

    [ confirm_api_v1_recurring_payment_url(payment), reject_api_v1_recurring_payment_url(payment) ].each do |url|
      post url, headers: api_headers(@api_key)

      assert_response :unprocessable_entity
      assert_equal "invalid_state", json_body["error"]
    end
    assert payment.reload.from_user_confirmed?
    assert_empty RecurringMatchRejection.where(entry: @entry)
    assert_nil @entry.transaction.reload.category
  end

  test "a confirmed payment from a hidden account only says that something is linked" do
    key = key_without_access_to_transaction
    RecurringTransaction::Allocator.new(@occurrence).allocate!(entry: @entry)

    row = list(key).sole
    payment = row["payments"].sole

    assert_equal [ true, nil, [] ], payment.values_at("linked", "transaction", "match_reasons")
    assert_no_match(/Netflix/, payment.to_s)
  end

  test "a suggestion from a hidden account shows nowhere and cannot be decided" do
    key = key_without_access_to_transaction
    before = list(key).sole
    suggestion = suggest(@entry, signals: { merchant: 0.35, amount: 0.3 })

    assert_equal before, list(key).sole
    assert_equal [ suggestion.id ], list.sole["payments"].pluck("id")

    [ -> { post confirm_api_v1_recurring_payment_url(suggestion), headers: api_headers(key) },
      -> { post reject_api_v1_recurring_payment_url(suggestion), headers: api_headers(key) },
      -> { delete api_v1_recurring_payment_url(suggestion), headers: api_headers(key) } ].each do |send_change|
      send_change.call
      assert_response :not_found
      assert_equal "record_not_found", json_body["error"]
    end
    assert suggestion.reload.allocation_suggested?
    assert_empty RecurringMatchRejection.where(entry: @entry)
  end

  test "a suggestion whose transaction was deleted stays" do
    key = key_without_access_to_transaction
    suggestion = suggest(@entry)
    suggestion.update!(entry: nil)

    assert_equal [ suggestion.id, false ], list(key).sole["payments"].sole.values_at("id", "linked")
  end

  test "a suggestion for a bill closed without payment is not confirmed" do
    suggestion = suggest(@entry)

    %w[skipped missed].each do |status|
      @occurrence.close!(status, source: "user")
      post confirm_api_v1_recurring_payment_url(suggestion), headers: api_headers(@api_key)

      assert_response :unprocessable_entity
      assert_equal "invalid_state", json_body["error"]
      assert suggestion.reload.allocation_suggested?
      assert_nil @entry.transaction.reload.category
    end

    post reject_api_v1_recurring_payment_url(suggestion), headers: api_headers(@api_key)
    assert_response :success
  end

  test "the list tells why a payment was suggested" do
    suggest(@entry, signals: { merchant: 0.35, amount: 0.0, date: 0.1, account: 0.1 })

    payment = list.sole["payments"].sole

    assert_equal [ "suggested", 0.7, %w[merchant amount date] ], payment.values_at("state", "match_confidence", "match_reasons")
  end

  test "someone who may not annotate the transaction links it without its category" do
    member = member_with_share(@account, "read_only")
    @series.update!(account: nil)
    key = create_api_key(member, scopes: [ "read_write" ])

    link(@entry, api_key: key)
    assert_response :created
    assert_nil @entry.transaction.reload.category

    later = occurrence_due(Date.new(2026, 6, 20))
    suggested = charge(15.99)
    suggestion = suggest(suggested, occurrence: later)
    post confirm_api_v1_recurring_payment_url(suggestion), headers: api_headers(key)
    assert_response :success
    assert_nil suggested.transaction.reload.category
  end

  test "a read-only share, a stranger and a read-only key cannot change payments" do
    member = member_with_share(@account, "read_only")
    stranger = users(:empty).tap { |user| enable_preview_features(user) }
    suggestion = suggest(@entry)

    {
      create_api_key(member, scopes: [ "read_write" ]) => [ :forbidden, "forbidden" ],
      create_api_key(stranger, scopes: [ "read_write" ]) => [ :not_found, "record_not_found" ],
      @read_only_api_key => [ :forbidden, "insufficient_scope" ]
    }.each do |key, (status, code)|
      each_change(suggestion) do |send_change|
        send_change.call(api_headers(key))
        assert_response status
        assert_equal code, json_body["error"]
      end
    end
    assert suggestion.reload.allocation_suggested?
    assert_equal 1, @occurrence.reload.allocations.count
  end

  test "unknown payments are not found, with a code" do
    [ SecureRandom.uuid, "not-a-uuid" ].each do |id|
      delete api_v1_recurring_payment_url(id), headers: api_headers(@api_key)

      assert_response :not_found
      assert_equal "record_not_found", json_body["error"]
    end
  end

  test "is closed without preview features, without the family's switch and without a key" do
    suggestion = suggest(@entry)

    each_change(suggestion) do |send_change|
      send_change.call({})
      assert_response :unauthorized
    end

    @family.update!(recurring_transactions_disabled: true)
    assert_changes_refused(suggestion, "recurring_disabled")

    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))
    assert_changes_refused(suggestion, "feature_disabled")
    assert suggestion.reload.allocation_suggested?
  end

  test "the number of queries does not grow with the payments" do
    suggest(@entry)
    list
    few = count_queries { list }
    3.times do |week|
      occurrence = occurrence_due(Date.new(2026, 6, 17) + week)
      suggest(charge(15.99), occurrence: occurrence)
      RecurringTransaction::Allocator.new(occurrence).allocate!(amount: 1)
    end

    assert_equal few, count_queries { list }
  end

  private

    def link(entry, **params)
      pay(transaction_id: entry.entryable_id, **params)
    end

    def pay(occurrence: @occurrence, api_key: @api_key, **params)
      post api_v1_recurring_occurrence_payments_url(occurrence), params: params, headers: api_headers(api_key), as: :json
    end

    def json_body
      JSON.parse(response.body)
    end

    def list(api_key = @api_key)
      get api_v1_recurring_occurrences_url(per_page: 100), headers: api_headers(api_key)
      assert_response :success
      json_body["recurring_occurrences"]
    end

    def each_change(suggestion)
      [
        ->(headers) { post api_v1_recurring_occurrence_payments_url(@occurrence), params: { amount: 1 }, headers: headers, as: :json },
        ->(headers) { delete api_v1_recurring_payment_url(suggestion), headers: headers },
        ->(headers) { post confirm_api_v1_recurring_payment_url(suggestion), headers: headers },
        ->(headers) { post reject_api_v1_recurring_payment_url(suggestion), headers: headers }
      ].each { |send_change| yield send_change }
    end

    def assert_changes_refused(suggestion, code)
      each_change(suggestion) do |send_change|
        send_change.call(api_headers(@api_key))
        assert_response :forbidden
        assert_equal code, json_body["error"]
      end
    end

    def suggest(entry, occurrence: @occurrence, signals: { name: 0.35 })
      RecurringTransaction::Allocator.new(occurrence)
                                     .allocate_matched!(entry: entry, state: "suggested", confidence: 0.7, signals: signals)
    end

    def charge(amount, name: "Netflix", currency: "USD", account: @account)
      account.entries.create!(date: Date.new(2026, 6, 14), amount: amount, currency: currency, name: name, entryable: Transaction.new)
    end

    def bill(currency:)
      @family.recurring_transactions.create!(
        name: "Bill in #{currency}", amount: 10_000, currency: currency, expected_day_of_month: 17,
        anchor_date: Date.new(2027, 6, 17), last_occurrence_date: Date.current, next_expected_date: Date.new(2027, 6, 17),
        status: "active", manual: true
      ).tap { |series| series.recurring_occurrences.destroy_all }
    end

    def occurrence_due(date, series: @series)
      series.recurring_occurrences.create!(family: @family, original_due_on: date, due_on: date, currency: series.currency)
    end

    # The bill is open to every member, its transaction is not.
    def key_without_access_to_transaction
      @series.update!(account: nil)
      member = create_member.tap { |user| enable_preview_features(user) }
      @account.account_shares.where(user: member).destroy_all
      create_api_key(member, scopes: [ "read_write" ])
    end

    def member_with_share(account, permission)
      create_member.tap do |member|
        enable_preview_features(member)
        AccountShare.create!(account: account, user: member, permission: permission)
      end
    end

    def create_member
      User.create!(family: @family, email: "member-#{SecureRandom.hex(4)}@example.com",
                   password: "password123", password_confirmation: "password123", role: "member")
    end

    def enable_preview_features(user)
      user.update!(preferences: (user.preferences || {}).merge("preview_features_enabled" => true))
    end

    def count_queries(&block)
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
      count
    end

    def create_api_key(user, scopes:, source: "web")
      api_key = ApiKey.create!(user: user, name: "Test #{scopes.first} key", scopes: scopes, source: source,
                               display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end
end
