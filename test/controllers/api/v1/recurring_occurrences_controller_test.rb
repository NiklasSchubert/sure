# frozen_string_literal: true

require "test_helper"

class Api::V1::RecurringOccurrencesControllerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 6, 15, 12)

    @user = users(:family_admin)
    enable_preview_features(@user)
    @family = @user.family
    @account = accounts(:depository)
    @series = recurring_transactions(:netflix_subscription)
    @family.recurring_occurrences.destroy_all
    @occurrence = occurrence_due(Date.new(2026, 6, 16))

    @user.api_keys.active.destroy_all
    @api_key = create_api_key(@user, scopes: [ "read_write" ])
    @read_only_api_key = create_api_key(@user, scopes: [ "read" ], source: "mobile")
  end

  test "lists an occurrence with its bill, dates, state and amounts" do
    @series.update!(name: "Streaming", autopay: true, payment_url: "https://pay.example.com")
    @occurrence.allocations.create!(allocated_amount: 5, currency: "USD", state: "confirmed", source: "user_created")
    @occurrence.snooze!(Date.new(2026, 6, 18))

    row = list.sole

    assert_equal @occurrence.id, row["id"]
    assert_equal @series.id, row["recurring_transaction_id"]
    assert_equal "Streaming", row["name"]
    assert_equal "2026-06-16", row["due_on"]
    assert_equal "2026-06-18", row["effective_due_on"]
    assert_equal "scheduled", row["status"]
    assert_equal "partial", row["state"]
    assert_equal [ "USD", 100 ], row.values_at("currency", "minor_unit_conversion")
    assert_equal [ "$15.99", 1599 ], row.values_at("expected_amount", "expected_amount_cents")
    assert_equal [ "$5.00", 500 ], row.values_at("paid_amount", "paid_amount_cents")
    assert_equal [ "$10.99", 1099 ], row.values_at("remaining_amount", "remaining_amount_cents")
    assert_equal false, row["amount_overridden"]
    assert_equal true, row["autopay"]
    assert_equal "https://pay.example.com", row["payment_url"]
    assert_equal true, row["can_change"]
    assert_equal @account.id, row.dig("account", "id")
    assert_equal @series.merchant.name, row.dig("merchant", "name")
  end

  test "sends the factor its minor units are scaled by" do
    { "HUF" => [ 1, 8000 ], "RSD" => [ 100, 800_000 ], "MGA" => [ 5, 40_000 ] }.each do |currency, scaled|
      @occurrence.update!(currency: currency, expected_amount: 8000)

      assert_equal scaled, list.sole.values_at("minor_unit_conversion", "expected_amount_cents"), currency
    end
  end

  test "names the state of each occurrence" do
    overdue = occurrence_due(Date.new(2026, 6, 1))
    upcoming = occurrence_due(Date.new(2026, 7, 16))
    paid = occurrence_due(Date.new(2026, 6, 2)).tap { |occurrence| occurrence.close!("paid", source: "user") }
    skipped = occurrence_due(Date.new(2026, 6, 3)).tap(&:skip!)
    paused = occurrence_due(Date.new(2026, 6, 4), series: recurring_transactions(:inactive_subscription))

    states = list.to_h { |row| [ row["id"], row["state"] ] }

    assert_equal({ overdue.id => "overdue", paid.id => "paid", skipped.id => "skipped", paused.id => "paused",
                   @occurrence.id => "due", upcoming.id => "upcoming" }, states)
  end

  test "leaves out rows closed for another month and missed ones" do
    occurrence_due(Date.new(2026, 5, 16)).skip!
    occurrence_due(Date.new(2026, 7, 16)).skip!
    occurrence_due(Date.new(2026, 6, 10)).miss!

    assert_equal [ @occurrence.id ], list.pluck("id")
  end

  test "pages by due date" do
    later = occurrence_due(Date.new(2026, 7, 16))

    get api_v1_recurring_occurrences_url(page: 2, per_page: 1), headers: api_headers(@read_only_api_key)

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal [ later.id ], body["recurring_occurrences"].pluck("id")
    assert_equal({ "page" => 2, "per_page" => 1, "total_count" => 2, "total_pages" => 2 }, body["pagination"])
  end

  test "generates occurrences for a family that has none" do
    RecurringOccurrence.where(family: @family).delete_all

    assert_not_empty list
  end

  test "the number of queries does not grow with the list" do
    list
    few = count_queries { list }
    5.times { |week| occurrence_due(Date.new(2026, 6, 17) + week.weeks) }
    occurrence_due(Date.new(2026, 6, 4), series: recurring_transactions(:inactive_subscription))

    assert_equal few, count_queries { list }
  end

  test "a read-only share can read but not change" do
    viewer = viewer_of_account
    key = create_api_key(viewer, scopes: [ "read_write" ])

    assert_equal false, list(api_key: key).sole["can_change"]

    each_change do |send_change|
      send_change.call(@occurrence.id, key)
      assert_response :forbidden
      assert_equal "forbidden", error_code
    end
    assert @occurrence.reload.scheduled?
    assert_nil @occurrence.expected_amount
  end

  test "a bill without an account can be changed by every member" do
    viewer = viewer_of_account
    @series.update!(account: nil)
    key = create_api_key(viewer, scopes: [ "read_write" ])

    assert_equal true, list(api_key: key).sole["can_change"]
    post skip_api_v1_recurring_occurrence_url(@occurrence), headers: api_headers(key)
    assert_response :success
  end

  test "another family's and an unshared bill are not found" do
    stranger = users(:empty)
    unshared_member = create_member
    @account.update!(owner: @user)

    [ stranger, unshared_member ].each do |user|
      enable_preview_features(user)
      key = create_api_key(user, scopes: [ "read_write" ])

      assert_empty list(api_key: key)
      each_change do |send_change|
        send_change.call(@occurrence.id, key)
        assert_response :not_found
      end
    end
    assert @occurrence.reload.scheduled?
  end

  # Clients take a 404 without this code for a server lacking the endpoint.
  test "answers 404 with a code for an unknown id" do
    [ SecureRandom.uuid, "not-a-uuid" ].each do |id|
      post skip_api_v1_recurring_occurrence_url(id), headers: api_headers(@api_key)
      assert_response :not_found
      assert_equal "record_not_found", error_code
    end
  end

  test "a read-only key cannot change" do
    each_change do |send_change|
      send_change.call(@occurrence.id, @read_only_api_key)
      assert_response :forbidden
      assert_equal "insufficient_scope", error_code
    end
    assert @occurrence.reload.scheduled?
  end

  test "requires authentication" do
    get api_v1_recurring_occurrences_url
    assert_response :unauthorized

    post skip_api_v1_recurring_occurrence_url(@occurrence)
    assert_response :unauthorized
  end

  test "is closed to users without preview features" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    assert_closed_with "feature_disabled"
  end

  test "is closed when the family switched recurring transactions off" do
    @family.update!(recurring_transactions_disabled: true)

    assert_closed_with "recurring_disabled"
  end

  test "mark_paid settles the rest and names the payment it recorded" do
    @occurrence.allocations.create!(allocated_amount: 5, currency: "USD", state: "confirmed", source: "user_created")

    post mark_paid_api_v1_recurring_occurrence_url(@occurrence), headers: api_headers(@api_key)

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "paid", body["state"]
    assert_equal 1599, body["paid_amount_cents"]
    assert_equal 0, body["remaining_amount_cents"]
    payment = @occurrence.allocations.find(body["recorded_payment_id"])
    assert_equal BigDecimal("10.99"), payment.allocated_amount
    assert_equal "user", @occurrence.reload.closed_source
  end

  test "skip closes the occurrence without a payment" do
    post skip_api_v1_recurring_occurrence_url(@occurrence), headers: api_headers(@api_key)

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "skipped", body["state"]
    assert_equal 0, body["paid_amount_cents"]
    assert_not body.key?("recorded_payment_id")
    assert @occurrence.reload.skipped?
  end

  test "reopen keeps payments, as on the web" do
    RecurringTransaction::Allocator.new(@occurrence).mark_paid!

    post reopen_api_v1_recurring_occurrence_url(@occurrence), headers: api_headers(@api_key)

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "scheduled", body["status"]
    assert_equal 1599, body["paid_amount_cents"]
    assert_equal 0, body["remaining_amount_cents"]
  end

  test "reopen with the recorded payment undoes mark_paid and keeps earlier payments" do
    @occurrence.allocations.create!(allocated_amount: 5, currency: "USD", state: "confirmed", source: "user_created")
    post mark_paid_api_v1_recurring_occurrence_url(@occurrence), headers: api_headers(@api_key)
    payment_id = JSON.parse(response.body)["recorded_payment_id"]

    post reopen_api_v1_recurring_occurrence_url(@occurrence),
         params: { discard_payment_id: payment_id }, headers: api_headers(@api_key), as: :json

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "partial", body["state"]
    assert_equal 1099, body["remaining_amount_cents"]
    assert_not RecurringAllocation.exists?(payment_id)
  end

  test "reopen discards neither a transaction's payment nor another bill's" do
    linked = @occurrence.allocations.create!(entry: entries(:transaction), allocated_amount: 5, currency: "USD",
                                             state: "confirmed", source: "user_confirmed")
    foreign = occurrence_due(Date.new(2026, 7, 16)).allocations.create!(allocated_amount: 5, currency: "USD",
                                                                      state: "confirmed", source: "user_created")

    [ linked, foreign ].each do |payment|
      @occurrence.skip!
      post reopen_api_v1_recurring_occurrence_url(@occurrence),
           params: { discard_payment_id: payment.id }, headers: api_headers(@api_key), as: :json

      assert_response :success
      assert RecurringAllocation.exists?(payment.id)
      @occurrence.reload
    end
  end

  test "undoing mark_paid or skip lets the occurrence follow its bill again" do
    %i[mark_paid skip].each do |action|
      @series.update!(amount: 15.99)
      reopened = close_and_reopen(action, restore_amount: true)

      assert_equal false, reopened["amount_overridden"], action
      assert_nil @occurrence.reload.expected_amount
      @series.update!(amount: 20)
      assert_equal 2000, list.sole["remaining_amount_cents"], action
    end
  end

  test "reopen without restore_amount keeps the amount, as on the web" do
    [ {}, { restore_amount: false } ].each do |params|
      @series.update!(amount: 15.99)
      assert_equal true, close_and_reopen(:skip, **params)["amount_overridden"]

      @series.update!(amount: 20)
      assert_equal 1599, list.sole["expected_amount_cents"]
      @occurrence.reload.override_amount!(nil)
    end
  end

  test "an overridden amount survives an undo that does not restore" do
    %i[mark_paid skip].each do |action|
      @occurrence.reload.override_amount!(12)
      close_and_reopen(action)

      @series.update!(amount: 20)
      assert_equal 1200, list.sole["remaining_amount_cents"], action
    end
  end

  test "a failed restore rolls the reopening back" do
    RecurringTransaction::Allocator.new(@occurrence).mark_paid!
    payment = @occurrence.allocations.sole
    RecurringOccurrence.any_instance.stubs(:override_amount!).raises(ActiveRecord::RecordInvalid.new(@occurrence))

    post reopen_api_v1_recurring_occurrence_url(@occurrence),
         params: { discard_payment_id: payment.id, restore_amount: true }, headers: api_headers(@api_key), as: :json

    assert_response :unprocessable_entity
    assert RecurringAllocation.exists?(payment.id)
    assert @occurrence.reload.paid?
  end

  test "a failed reopen keeps the payment" do
    RecurringTransaction::Allocator.new(@occurrence).mark_paid!
    payment = @occurrence.allocations.sole
    RecurringOccurrence.any_instance.stubs(:reopen!).raises(ActiveRecord::RecordInvalid.new(@occurrence))

    post reopen_api_v1_recurring_occurrence_url(@occurrence),
         params: { discard_payment_id: payment.id }, headers: api_headers(@api_key), as: :json

    assert_response :unprocessable_entity
    assert RecurringAllocation.exists?(payment.id)
    assert @occurrence.reload.paid?
  end

  test "snooze moves the effective date" do
    patch snooze_api_v1_recurring_occurrence_url(@occurrence),
          params: { until: "2026-06-30" }, headers: api_headers(@api_key), as: :json

    assert_response :success
    assert_equal %w[2026-06-16 2026-06-30], JSON.parse(response.body).values_at("due_on", "effective_due_on")
  end

  test "snooze rejects a date it cannot read" do
    [ nil, "", "soon", "2026-02-30", [ "2026-06-30" ], { "day" => 1 } ].each do |until_date|
      patch snooze_api_v1_recurring_occurrence_url(@occurrence),
            params: { until: until_date }, headers: api_headers(@api_key), as: :json

      assert_response :unprocessable_entity
      assert_equal "validation_failed", error_code
    end
    assert_nil @occurrence.reload.snoozed_until
  end

  test "override_amount changes this occurrence only" do
    patch override_amount_api_v1_recurring_occurrence_url(@occurrence),
          params: { amount: "20.50" }, headers: api_headers(@api_key), as: :json

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 2050, body["expected_amount_cents"]
    assert_equal true, body["amount_overridden"]
    assert_equal BigDecimal("15.99"), @series.reload.amount
  end

  test "override_amount rejects what is not an amount" do
    [ nil, "", "abc", "12abc", "NaN", "-1", "1e30", [ "5" ], { "value" => 5 } ].each do |amount|
      patch override_amount_api_v1_recurring_occurrence_url(@occurrence),
            params: { amount: amount }, headers: api_headers(@api_key), as: :json

      assert_response :unprocessable_entity, "for #{amount.inspect}"
      assert_equal "validation_failed", error_code
      assert_predicate JSON.parse(response.body)["errors"], :present?
    end
    assert_nil @occurrence.reload.expected_amount
  end

  test "a closed occurrence only reopens" do
    @occurrence.skip!

    each_change(except: :reopen) do |send_change|
      send_change.call(@occurrence.id, @api_key)
      assert_response :unprocessable_entity
      assert_equal "invalid_state", error_code
    end
    assert @occurrence.reload.skipped?
    assert_empty @occurrence.allocations
  end

  test "an open occurrence does not reopen" do
    post reopen_api_v1_recurring_occurrence_url(@occurrence), headers: api_headers(@api_key)

    assert_response :unprocessable_entity
    assert_equal "invalid_state", error_code
  end

  private

    def list(api_key: @read_only_api_key)
      get api_v1_recurring_occurrences_url(per_page: 100), headers: api_headers(api_key)
      assert_response :success
      JSON.parse(response.body)["recurring_occurrences"]
    end

    def close_and_reopen(action, **params)
      post url_for([ action, :api, :v1, @occurrence ]), headers: api_headers(@api_key)
      assert_response :success
      payment_id = JSON.parse(response.body)["recorded_payment_id"]

      post reopen_api_v1_recurring_occurrence_url(@occurrence),
           params: { discard_payment_id: payment_id, **params }, headers: api_headers(@api_key), as: :json
      assert_response :success
      JSON.parse(response.body)
    end

    def error_code
      JSON.parse(response.body)["error"]
    end

    def each_change(except: nil)
      changes = {
        mark_paid: ->(id, key) { post mark_paid_api_v1_recurring_occurrence_url(id), headers: api_headers(key) },
        skip: ->(id, key) { post skip_api_v1_recurring_occurrence_url(id), headers: api_headers(key) },
        reopen: ->(id, key) { post reopen_api_v1_recurring_occurrence_url(id), headers: api_headers(key) },
        snooze: ->(id, key) { patch snooze_api_v1_recurring_occurrence_url(id, until: "2026-06-30"), headers: api_headers(key) },
        override_amount: ->(id, key) { patch override_amount_api_v1_recurring_occurrence_url(id, amount: "1"), headers: api_headers(key) }
      }
      changes.except(except).each_value { |send_change| yield send_change }
    end

    def assert_closed_with(code)
      get api_v1_recurring_occurrences_url, headers: api_headers(@api_key)
      assert_response :forbidden
      assert_equal code, error_code

      each_change do |send_change|
        send_change.call(@occurrence.id, @api_key)
        assert_response :forbidden
        assert_equal code, error_code
      end
      assert @occurrence.reload.scheduled?
    end

    def occurrence_due(date, series: @series)
      series.recurring_occurrences.create!(family: @family, original_due_on: date, due_on: date, currency: series.currency)
    end

    def viewer_of_account
      create_member.tap do |viewer|
        enable_preview_features(viewer)
        @account.update!(owner: @user)
        AccountShare.create!(account: @account, user: viewer, permission: "read_only")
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
