# frozen_string_literal: true

require "test_helper"

class Api::V1::RecurringPaymentCandidatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 6, 15, 12)

    @user = users(:family_admin)
    enable_preview_features(@user)
    @family = @user.family
    @account = accounts(:depository)
    @account.update!(owner: @user)
    @series = recurring_transactions(:netflix_subscription)
    @occurrence = @series.recurring_occurrences.create!(
      family: @family, original_due_on: Date.new(2026, 6, 14), due_on: Date.new(2026, 6, 14), currency: "USD"
    )
    @match = charge("Netflix", 15.99, merchant: @series.merchant)
    @unrelated = charge("Groceries", 16.5)

    @user.api_keys.active.destroy_all
    @api_key = create_api_key(@user, scopes: [ "read" ])
  end

  test "lists what the matcher recognizes first, with its reasons" do
    body = candidates

    ranked = body["ranked"].sole
    assert_equal [ @match.entryable_id, "Netflix", "2026-06-14", "$15.99", 1599, "USD", 100 ],
                 ranked.values_at("id", "name", "date", "amount", "amount_cents", "currency", "minor_unit_conversion")
    assert_equal @account.name, ranked.dig("account", "name")
    assert_equal %w[merchant amount date], ranked["match_reasons"]
    assert_nil ranked["remaining_amount_cents"]

    others = body["others"].pluck("id")
    assert_includes others, @unrelated.entryable_id
    assert_not_includes others, @match.entryable_id
  end

  test "a search answers alone, with ranked ones too, whatever their date" do
    old = charge("Netflix gift card", 50, date: Date.new(2025, 1, 5))

    body = candidates(q: " netflix ")

    assert_empty body["ranked"]
    assert_equal [ @match.entryable_id, old.entryable_id ], body["others"].pluck("id")
    assert_empty candidates(q: "no such thing")["others"]
    assert_empty candidates(q: "netflix\0nothing")["others"]
  end

  test "tells what other bills leave of a transaction, unless the bill is hidden" do
    other = @family.recurring_transactions.create!(
      name: "Hosting", amount: 10, currency: "USD", account: accounts(:credit_card), expected_day_of_month: 15,
      last_occurrence_date: Date.current, next_expected_date: Date.current, status: "active", manual: true
    ).recurring_occurrences.order(:due_on).first
    RecurringTransaction::Allocator.new(other).allocate!(entry: @unrelated, amount: 10)
    unrelated = ->(body) { body["others"].find { |candidate| candidate["id"] == @unrelated.entryable_id } }

    assert_equal [ "$6.50", 650 ], unrelated.(candidates).values_at("remaining_amount", "remaining_amount_cents")

    member = create_member
    accounts(:credit_card).account_shares.where(user: member).destroy_all
    AccountShare.create!(account: @account, user: member, permission: "read_only")
    assert_nil unrelated.(candidates(api_key: create_api_key(member, scopes: [ "read" ])))["remaining_amount_cents"]
  end

  test "the number of queries does not grow with the transactions" do
    @series.update!(account: nil)
    candidates
    few = count_queries { candidates }
    5.times { |number| charge("Shop #{number}", 15, account: accounts(:connected)) }

    assert_equal few, count_queries { candidates }
  end

  test "another family's bill is not found" do
    stranger = users(:empty).tap { |user| enable_preview_features(user) }

    get_candidates(create_api_key(stranger, scopes: [ "read" ]))

    assert_response :not_found
    assert_equal "record_not_found", JSON.parse(response.body)["error"]
  end

  test "is closed without a key and without the feature" do
    get api_v1_recurring_occurrence_payment_candidates_url(@occurrence)
    assert_response :unauthorized

    @family.update!(recurring_transactions_disabled: true)
    get_candidates(@api_key)
    assert_response :forbidden
    assert_equal "recurring_disabled", JSON.parse(response.body)["error"]
  end

  private

    def candidates(api_key: @api_key, **params)
      get_candidates(api_key, **params)
      assert_response :success
      JSON.parse(response.body)
    end

    def get_candidates(api_key, **params)
      get api_v1_recurring_occurrence_payment_candidates_url(@occurrence), params: params, headers: api_headers(api_key)
    end

    def charge(name, amount, date: Date.new(2026, 6, 14), merchant: nil, account: @account)
      account.entries.create!(date: date, amount: amount, currency: "USD", name: name, entryable: Transaction.new(merchant: merchant))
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

    def create_api_key(user, scopes:)
      api_key = ApiKey.create!(user: user, name: "Test key", scopes: scopes, source: "web", display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end
end
