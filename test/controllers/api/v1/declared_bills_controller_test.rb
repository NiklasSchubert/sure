# frozen_string_literal: true

require "test_helper"

class Api::V1::DeclaredBillsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    @family = @user.family
    @account = accounts(:depository)
    @category = categories(:food_and_drink)
    @series = recurring_transactions(:netflix_subscription)

    @user.api_keys.active.destroy_all
    @api_key = create_api_key(@user, scopes: [ "read_write" ])
    @read_only_api_key = create_api_key(@user, scopes: [ "read" ], source: "mobile")
    @other_family = families(:empty)
  end

  test "creates a bill with its schedule and answers what the edit form needs" do
    due = Date.current + 5

    assert_difference -> { @family.recurring_transactions.count } => 1 do
      create_bill(
        name: "Water", amount: "1234.5678", currency: "EUR", account_id: @account.id, first_due_on: due.iso8601,
        frequency_preset: "interval", frequency_interval: 3, frequency_interval_unit: "weekly",
        payment_url: "pay.example.com", autopay: true, notes: "Meter 7", bank_reference: "VN 4711",
        reference_only: true, category_id: @category.id
      )
    end
    assert_response :created

    series = @family.recurring_transactions.find(json["id"])
    assert series.manual?
    assert series.active?
    assert_equal due, series.recurring_occurrences.minimum(:due_on)

    assert_equal(
      {
        "display_name" => "Water", "amount_decimal" => "1234.5678", "currency" => "EUR", "bill_type" => "bill",
        "category_id" => @category.id, "payment_url" => "https://pay.example.com", "autopay" => true,
        "notes" => "Meter 7", "bank_reference" => "VN 4711", "reference_only" => true,
        "next_due_date" => due.iso8601, "frequency_preset" => "interval", "frequency_interval" => 3,
        "frequency_interval_unit" => "weekly", "frequency_weekday" => due.wday,
        "frequency_day_of_month" => nil, "frequency_second_day_of_month" => nil,
        "frequency_month_of_year" => nil, "frequency_once_on" => due.iso8601
      },
      json.slice("display_name", "amount_decimal", "currency", "bill_type", "category_id", "payment_url", "autopay",
                 "notes", "bank_reference", "reference_only", "next_due_date", *json.keys.grep(/\Afrequency_/))
    )
    assert_equal @account.id, json.dig("account", "id")
  end

  test "creates income as a negative amount without a category" do
    create_bill(name: "Salary", amount: "2500", first_due_on: Date.current.iso8601, frequency_preset: "biweekly",
                is_income: true, category_id: @category.id)
    assert_response :created

    assert_equal "income", json["bill_type"]
    assert_equal "-2500.0", json["amount_decimal"]
    assert_nil json["category_id"]
  end

  test "create answers 422 with the reason for each invalid field" do
    valid = { name: "Water", amount: "40", account_id: @account.id, first_due_on: Date.current.iso8601, frequency_preset: "monthly" }
    other_category = @other_family.categories.create!(name: "Theirs", color: "#000000")
    messages = I18n.t("recurring_transactions.create")

    {
      { amount: "0" } => messages[:amount_invalid],
      { amount: "abc" } => messages[:amount_invalid],
      { amount: "1.23456" } => messages[:amount_too_precise],
      { first_due_on: "31.12.2026" } => messages[:due_date_required],
      { account_id: other_family_account.id } => messages[:account_invalid],
      { category_id: other_category.id } => nil,
      { category_id: "not-a-uuid" } => messages[:category_invalid],
      { name: "" } => nil,
      { amount: "1e15" } => nil,
      { amount: "999999999999999.99999999" } => nil,
      { frequency_preset: "daily" } => nil,
      { frequency_preset: "custom" } => nil,
      { frequency_preset: "interval", frequency_interval: 0, frequency_interval_unit: "monthly" } => nil,
      { payment_url: "javascript:alert(1)" } => nil
    }.each do |invalid, message|
      assert_no_difference -> { RecurringTransaction.count }, "#{invalid} must not be saved" do
        create_bill(**valid, **invalid)
      end
      assert_invalid(message)
    end
  end

  test "create answers 422 for a bill that already exists" do
    bill = { name: "Water", amount: "40", first_due_on: Date.current.iso8601, frequency_preset: "monthly" }
    create_bill(**bill)
    assert_response :created

    assert_no_difference(-> { RecurringTransaction.count }) { create_bill(**bill) }
    assert_invalid(I18n.t("recurring_transactions.create.already_exists"))
  end

  test "a read-only account share is no destination for a bill" do
    viewer = create_viewer
    key = create_api_key(viewer, scopes: [ "read_write" ])

    assert_no_difference -> { RecurringTransaction.count } do
      create_bill(name: "Water", amount: "40", account_id: @account.id, first_due_on: Date.current.iso8601,
                  frequency_preset: "monthly", api_key: key)
    end
    assert_invalid(I18n.t("recurring_transactions.create.account_invalid"))
  end

  test "shows a detected series under its merchant's name with the implicit monthly schedule" do
    get api_v1_declared_bill_url(@series), headers: api_headers(@read_only_api_key)
    assert_response :success

    assert_equal @series.merchant.name, json["display_name"]
    assert_equal "15.99", json["amount_decimal"]
    assert_equal "monthly", json["frequency_preset"]
    assert_equal 5, json["frequency_day_of_month"]
  end

  test "updates every field of the edit form" do
    credit_card = accounts(:credit_card)

    update_bill(
      name: "Streaming", amount: "17.99", account_id: credit_card.id, bill_type: "subscription",
      category_id: @category.id, payment_url: "https://pay.example.com", autopay: true, notes: "Family plan",
      bank_reference: "VN 4711", reference_only: true, renews_on: "2027-03-01", trial_ends_on: "2027-01-15",
      cancelled_on: "2027-02-01", frequency_preset: "semimonthly", frequency_day_of_month: 1,
      frequency_second_day_of_month: -1
    )
    assert_response :success

    @series.reload
    assert_equal [ "Streaming", 17.99, credit_card, @category ], [ @series.name, @series.amount, @series.account, @series.category ]
    assert @series.typed_subscription?
    assert @series.autopay?
    assert @series.reference_only?
    assert @series.schedule_pinned?
    assert_equal [ 1, -1 ], @series.recurrence_rules.map(&:day_of_month)
    assert_equal [ "2027-03-01", "2027-01-15", "2027-02-01" ], json.values_at("renews_on", "trial_ends_on", "cancelled_on")
    assert_equal [ "semimonthly", 1, -1 ], json.values_at("frequency_preset", "frequency_day_of_month", "frequency_second_day_of_month")
  end

  test "update changes only the given fields" do
    @series.update!(notes: "Keep", category: @category)

    update_bill(amount: "16.99")
    assert_response :success

    @series.reload
    assert_equal [ 16.99, "Keep", @category ], [ @series.amount, @series.notes, @series.category ]
    assert_nil @series.name
    assert_not @series.schedule_pinned?
  end

  test "a new cadence moves the date that lists show" do
    travel_to Date.new(2026, 10, 10) do
      @series.update!(next_expected_date: Date.new(2026, 11, 5), last_occurrence_date: Date.new(2026, 10, 5))
      update_bill(frequency_preset: "monthly", frequency_day_of_month: 20)
      assert_response :success

      assert_equal 20, json["frequency_day_of_month"]
      assert_equal json["next_due_date"], json["next_expected_date"]
      assert_equal 20, @series.reload.next_expected_date.day
    end
  end

  test "an installment plan ends after its number of payments" do
    create_bill(name: "Sofa", amount: "120", first_due_on: (Date.current + 5).iso8601, frequency_preset: "monthly")
    sofa = @family.recurring_transactions.find(json["id"])

    update_bill(sofa, bill_type: "installment", end_after_count: 4)
    assert_response :success

    assert_equal [ "installment", "after_count", 4 ], json.values_at("bill_type", "end_mode", "end_after_count")
    assert_equal 4, sofa.recurring_occurrences.count
  end

  test "income keeps its sign and kind and takes no category" do
    @series.update!(bill_type: "income", amount: -2000)

    update_bill(amount: "2500", category_id: @category.id)
    assert_response :success
    assert_equal [ -2500, nil ], [ @series.reload.amount, @series.category ]

    update_bill(bill_type: "bill")
    assert_invalid
    assert @series.reload.typed_income?
  end

  test "update answers 422 and saves nothing for an invalid field" do
    other_category = @other_family.categories.create!(name: "Theirs", color: "#000000")
    messages = I18n.t("recurring_transactions.create")

    {
      { amount: "0" } => messages[:amount_invalid],
      { amount: "Infinity" } => messages[:amount_invalid],
      { amount: nil } => messages[:amount_invalid],
      { amount: "1.23456" } => messages[:amount_too_precise],
      { amount: "1000000000000000" } => nil,
      { account_id: other_family_account.id } => nil,
      { category_id: other_category.id } => messages[:category_invalid],
      { category_id: "not-a-uuid" } => messages[:category_invalid],
      { bill_type: "income" } => nil,
      { bill_type: "loan" } => nil,
      { renews_on: "soon" } => nil,
      { end_after_count: 601 } => nil,
      { frequency_preset: "daily" } => nil,
      { frequency_day_of_month: 3 } => nil,
      { frequency_preset: "monthly", frequency_day_of_month: 32 } => nil,
      { frequency_preset: "weekly" } => nil,
      { frequency_preset: "weekly", frequency_weekday: "friday" } => nil,
      { frequency_preset: "monthly", frequency_day_of_month: "5th" } => nil,
      { frequency_preset: "once", frequency_once_on: "31.12.2026" } => messages[:due_date_required],
      { bank_reference: "ab" } => nil,
      { payment_url: "javascript:alert(1)" } => nil
    }.each do |invalid, message|
      before = @series.reload.attributes
      update_bill(notes: "Changed", **invalid)
      assert_invalid(message)
      assert_equal before, @series.reload.attributes, "#{invalid} must not change anything"
      assert_empty @series.recurrence_rules
    end
  end

  test "update answers 422 when the new identity is taken" do
    bill = { amount: "40", account_id: @account.id, first_due_on: Date.current.iso8601, frequency_preset: "monthly" }
    create_bill(name: "Water", **bill)
    create_bill(name: "Power", **bill)
    power = @family.recurring_transactions.find(json["id"])

    update_bill(power, name: "Water", notes: "Changed")
    assert_invalid(I18n.t("recurring_transactions.create.already_exists"))
    assert_equal [ "Power", nil ], [ power.reload.name, power.notes ]
  end

  test "takes the largest amount the column keeps" do
    update_bill(amount: "999999999999999.9999")
    assert_response :success
    assert_equal "999999999999999.9999", json["amount_decimal"]
  end

  test "reads autopay without a value as off, on create and update" do
    create_bill(name: "Water", amount: "40", first_due_on: Date.current.iso8601, frequency_preset: "monthly", autopay: nil)
    assert_response :created
    assert_equal false, json["autopay"]

    @series.update!(autopay: true)
    update_bill(autopay: nil)
    assert_response :success
    assert_not @series.reload.autopay?
  end

  test "moving the day of a bill that starts later keeps it after its first due date" do
    travel_to Date.new(2026, 10, 10) do
      create_bill(name: "Lease", amount: "40", first_due_on: "2027-02-07", frequency_preset: "monthly")
      lease = @family.recurring_transactions.find(json["id"])
      assert_empty lease.recurring_occurrences

      update_bill(lease, frequency_preset: "monthly", frequency_day_of_month: 20)
      assert_equal "2027-02-20", json["next_expected_date"]

      update_bill(lease, frequency_preset: "monthly", frequency_day_of_month: 3)
      assert_equal "2027-03-03", json["next_expected_date"]
    end
  end

  test "sending back the schedule it answered changes nothing" do
    due = Date.current + 5
    rules_by_preset = {
      "monthly" => [ { frequency: "monthly", day_of_month: -1 } ],
      "weekly" => [ { frequency: "weekly", weekday: 5 } ],
      "biweekly" => [ { frequency: "weekly", weekday: 5, interval: 2 } ],
      "semimonthly" => [ { frequency: "monthly", day_of_month: 1 }, { frequency: "monthly", day_of_month: 15, position: 1 } ],
      "quarterly" => [ { frequency: "monthly", day_of_month: 31, interval: 3 } ],
      "semiannual" => [ { frequency: "monthly", day_of_month: 2, interval: 6 } ],
      "annual" => [ { frequency: "yearly", day_of_month: 1, month_of_year: 3 } ],
      "interval" => [ { frequency: "yearly", day_of_month: 1, month_of_year: 3, interval: 2 } ],
      "once" => [ { frequency: "yearly", day_of_month: due.day, month_of_year: due.month } ],
      "custom" => [ { frequency: "monthly", weekday: 5, weekday_ordinal: 3 } ]
    }

    # A series from before there were rules
    assert_schedule_survives_round_trip("monthly")

    rules_by_preset.each do |preset, rules|
      @series.reload.recurrence_rules.destroy_all
      ending = preset == "once" ? { end_mode: "after_count", end_after_count: 1 } : { end_mode: "never", end_after_count: nil }
      @series.update!(anchor_date: due, next_expected_date: due, **ending)
      rules.each { |rule| @series.recurrence_rules.create!(rule) }

      assert_schedule_survives_round_trip(preset)
    end
  end

  test "deleting a detected series keeps it from being detected again" do
    assert_no_difference -> { RecurringTransaction.count } do
      delete api_v1_declared_bill_url(@series), headers: api_headers(@api_key)
    end
    assert_response :success
    assert @series.reload.ended?
  end

  test "deleting a manual series removes it" do
    @series.update!(manual: true)

    delete api_v1_declared_bill_url(@series), headers: api_headers(@api_key)
    assert_response :success
    assert_not RecurringTransaction.exists?(@series.id)
  end

  # Clients take a 404 without the record_not_found code for a server lacking the endpoint.
  test "does not find another family's, an inaccessible or a missing series" do
    theirs = @other_family.recurring_transactions.create!(
      name: "Theirs", amount: 10, currency: "USD", expected_day_of_month: 1,
      last_occurrence_date: Date.current, next_expected_date: Date.current + 30
    )
    @account.update!(owner: @user)
    stranger_key = create_api_key(create_member, scopes: [ "read_write" ])

    [ [ theirs.id, @api_key ], [ SecureRandom.uuid, @api_key ], [ "not-a-uuid", @api_key ], [ @series.id, stranger_key ] ].each do |id, key|
      get api_v1_declared_bill_url(id), headers: api_headers(key)
      assert_not_found
      update_bill(id, notes: "Mine", api_key: key)
      assert_not_found
      delete api_v1_declared_bill_url(id), headers: api_headers(key)
      assert_not_found
    end

    assert_nil theirs.reload.notes
    assert_nil @series.reload.notes
  end

  test "a read-only share can read but neither change nor delete" do
    key = create_api_key(create_viewer, scopes: [ "read_write" ])

    get api_v1_declared_bill_url(@series), headers: api_headers(key)
    assert_response :success

    update_bill(notes: "Mine", api_key: key)
    assert_forbidden "forbidden"
    delete api_v1_declared_bill_url(@series), headers: api_headers(key)
    assert_forbidden "forbidden"

    assert_nil @series.reload.notes
    assert @series.active?
  end

  test "a read-only key cannot write" do
    assert_no_difference -> { RecurringTransaction.count } do
      create_bill(name: "Water", amount: "40", first_due_on: Date.current.iso8601, frequency_preset: "monthly", api_key: @read_only_api_key)
    end
    assert_forbidden "insufficient_scope"
    update_bill(notes: "Mine", api_key: @read_only_api_key)
    assert_forbidden "insufficient_scope"
    delete api_v1_declared_bill_url(@series), headers: api_headers(@read_only_api_key)
    assert_forbidden "insufficient_scope"
  end

  test "only deleting works without preview features or with recurring switched off" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))
    assert_gated "feature_disabled"

    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => true))
    @family.update!(recurring_transactions_disabled: true)
    assert_gated "recurring_disabled"

    delete api_v1_declared_bill_url(@series), headers: api_headers(@api_key)
    assert_response :success
  end

  test "requires authentication and a body" do
    get api_v1_declared_bill_url(@series)
    assert_response :unauthorized
    post api_v1_declared_bills_url
    assert_response :unauthorized

    post api_v1_declared_bills_url, headers: api_headers(@api_key), as: :json
    assert_response :bad_request
  end

  private

    def json
      JSON.parse(response.body)
    end

    def create_bill(api_key: @api_key, **fields)
      post api_v1_declared_bills_url, params: { declared_bill: fields }, headers: api_headers(api_key), as: :json
    end

    def update_bill(series = @series, api_key: @api_key, **fields)
      patch api_v1_declared_bill_url(series), params: { declared_bill: fields }, headers: api_headers(api_key), as: :json
    end

    def assert_invalid(message = nil)
      assert_response :unprocessable_entity
      assert_equal "validation_failed", json["error"]
      assert_predicate json["errors"], :any?
      assert_includes json["errors"], message if message
    end

    def assert_schedule_survives_round_trip(preset)
      get api_v1_declared_bill_url(@series), headers: api_headers(@api_key)
      assert_equal preset, json["frequency_preset"]
      before = schedule_state

      update_bill(notes: preset, **json.select { |key, _| key.start_with?("frequency_") }.symbolize_keys)
      assert_response :success
      assert_equal before, schedule_state, preset
      assert_not @series.reload.schedule_pinned?, preset
    end

    def schedule_state
      @series.reload
      [ @series.recurrence_rules.map(&:attributes),
        @series.slice(:expected_day_of_month, :anchor_date, :next_expected_date, :end_mode, :end_after_count) ]
    end

    def assert_not_found
      assert_response :not_found
      assert_equal "record_not_found", json["error"]
    end

    def assert_forbidden(code)
      assert_response :forbidden
      assert_equal code, json["error"]
    end

    def assert_gated(code)
      get api_v1_declared_bill_url(@series), headers: api_headers(@api_key)
      assert_forbidden code
      create_bill(name: "Water", amount: "40", first_due_on: Date.current.iso8601, frequency_preset: "monthly")
      assert_forbidden code
      update_bill(notes: "Mine")
      assert_forbidden code
    end

    def other_family_account
      @other_family_account ||= @other_family.accounts.create!(name: "Other", balance: 0, currency: "USD", accountable: Depository.new)
    end

    def create_member
      User.create!(family: @family, email: "member-#{SecureRandom.hex(4)}@example.com", role: "member",
                   password: "password123", password_confirmation: "password123",
                   preferences: { "preview_features_enabled" => true })
    end

    def create_viewer
      @account.update!(owner: @user)
      create_member.tap { |viewer| AccountShare.create!(account: @account, user: viewer, permission: "read_only") }
    end

    def create_api_key(user, scopes:, source: "web")
      api_key = ApiKey.create!(user: user, name: "Test #{scopes.first} key", scopes: scopes, source: source,
                               display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end
end
