# frozen_string_literal: true

require "test_helper"

class Api::V1::RecurringSuggestionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    enable_preview_features(@user)
    @family = @user.family
    @account = accounts(:depository)
    @account.update!(owner: @user)
    @family.recurring_transactions.suggested.destroy_all
    @suggestion = suggested("Gym", 30)

    @user.api_keys.active.destroy_all
    @api_key = create_api_key(@user, scopes: [ "read_write" ])
    @read_only_api_key = create_api_key(@user, scopes: [ "read" ], source: "mobile")
  end

  test "lists suggested bills and income, and nothing else" do
    income = suggested("Salary", -2500, bill_type: "income")

    rows = list.index_by { |row| row["id"] }

    assert_equal [ @suggestion.id, income.id ].sort, rows.keys.sort
    assert_equal [ "Gym", "bill", 3000, 100, 3, true ],
                 rows[@suggestion.id].values_at("display_name", "bill_type", "amount_cents", "minor_unit_conversion", "occurrence_count", "can_change")
    assert_equal [ "income", -250_000 ], rows[income.id].values_at("bill_type", "amount_cents")
  end

  test "sends the factor its minor units are scaled by" do
    { "HUF" => [ 1, 8000 ], "JPY" => [ 1, 8000 ], "KWD" => [ 1000, 8_000_000 ] }.each do |currency, scaled|
      @suggestion.update!(currency: currency, amount: 8000)

      assert_equal scaled, list.sole.values_at("minor_unit_conversion", "amount_cents"), currency
    end
  end

  test "names a suggestion by its merchant when it has no name" do
    @suggestion.update!(name: nil, merchant: merchants(:netflix))

    assert_equal merchants(:netflix).name, list.sole["display_name"]
  end

  test "confirming makes it an active bill with due dates" do
    post confirm_api_v1_recurring_suggestion_url(@suggestion), headers: api_headers(@api_key)

    assert_response :success
    assert_equal "active", JSON.parse(response.body)["status"]
    assert @suggestion.reload.active?
    assert_not_empty @suggestion.recurring_occurrences
    assert_empty list
  end

  test "dismissing ends it, so it is not suggested again" do
    post dismiss_api_v1_recurring_suggestion_url(@suggestion), headers: api_headers(@api_key)

    assert_response :success
    assert @suggestion.reload.ended?
    assert_empty list
  end

  test "only a suggested series is confirmed or dismissed" do
    %w[active inactive ended].each do |status|
      @suggestion.update!(status: status)

      each_decision do |url|
        post url, headers: api_headers(@api_key)
        assert_response :unprocessable_entity
        assert_equal "invalid_state", error_code
      end
      assert_equal status, @suggestion.reload.status
    end
  end

  test "a read-only share sees the suggestion but cannot decide" do
    member = create_member
    AccountShare.create!(account: @account, user: member, permission: "read_only")
    key = create_api_key(member, scopes: [ "read_write" ])

    assert_equal false, list(key).sole["can_change"]
    assert_decisions_refused(key, :forbidden, "forbidden")
  end

  test "strangers, unshared members and read-only keys cannot decide" do
    stranger = users(:empty).tap { |user| enable_preview_features(user) }

    [ stranger, create_member ].each do |user|
      key = create_api_key(user, scopes: [ "read_write" ])
      assert_empty list(key)
      assert_decisions_refused(key, :not_found, "record_not_found")
    end
    assert_decisions_refused(@read_only_api_key, :forbidden, "insufficient_scope")
  end

  test "is closed without a key and without the feature" do
    get api_v1_recurring_suggestions_url
    assert_response :unauthorized

    @family.update!(recurring_transactions_disabled: true)
    assert_decisions_refused(@api_key, :forbidden, "recurring_disabled")
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))
    get api_v1_recurring_suggestions_url, headers: api_headers(@api_key)
    assert_response :forbidden
    assert_equal "feature_disabled", error_code
  end

  test "the number of queries does not grow with the list" do
    list
    few = count_queries { list }
    3.times { |number| suggested("Club #{number}", 10 + number) }

    assert_equal few, count_queries { list }
  end

  private

    def suggested(name, amount, bill_type: "bill")
      @family.recurring_transactions.create!(
        name: name, amount: amount, currency: "USD", account: @account, bill_type: bill_type, expected_day_of_month: 5,
        last_occurrence_date: 1.month.ago.to_date, next_expected_date: 5.days.from_now.to_date,
        status: "suggested", occurrence_count: 3, manual: false
      )
    end

    def list(api_key = @read_only_api_key)
      get api_v1_recurring_suggestions_url(per_page: 100), headers: api_headers(api_key)
      assert_response :success
      JSON.parse(response.body)["recurring_suggestions"]
    end

    def each_decision(&block)
      [ confirm_api_v1_recurring_suggestion_url(@suggestion), dismiss_api_v1_recurring_suggestion_url(@suggestion) ].each(&block)
    end

    def assert_decisions_refused(api_key, status, code)
      each_decision do |url|
        post url, headers: api_headers(api_key)
        assert_response status
        assert_equal code, error_code
      end
      assert @suggestion.reload.suggested?
    end

    def error_code
      JSON.parse(response.body)["error"]
    end

    def create_member
      User.create!(family: @family, email: "member-#{SecureRandom.hex(4)}@example.com",
                   password: "password123", password_confirmation: "password123", role: "member")
          .tap { |member| enable_preview_features(member) }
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
      api_key = ApiKey.create!(user: user, name: "Test #{scopes.first} key", scopes: scopes, source: source, display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end
end
