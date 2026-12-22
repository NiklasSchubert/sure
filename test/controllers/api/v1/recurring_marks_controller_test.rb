# frozen_string_literal: true

require "test_helper"

class Api::V1::RecurringMarksControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = accounts(:depository)
    @transaction = create_transaction(account: @account, amount: 61.25, name: "Invented Gym", date: Date.current).transaction

    @user.api_keys.active.destroy_all
    @api_key = create_api_key(@user, scopes: [ "read_write" ])
    @read_only_api_key = create_api_key(@user, scopes: [ "read" ], source: "mobile")
  end

  test "creates a manual series from the transaction" do
    assert_difference -> { @family.recurring_transactions.count } => 1 do
      mark(@transaction.id)
    end
    assert_response :created

    body = JSON.parse(response.body)
    series = @family.recurring_transactions.find(body["id"])
    assert series.manual?
    assert_equal "Invented Gym", body["name"]
    assert_equal 6125, body["amount_cents"]
    assert_equal @account.id, body.dig("account", "id")
  end

  test "answers 409 when a series already covers the transaction" do
    mark(@transaction.id)
    assert_response :created

    assert_no_difference -> { RecurringTransaction.count } do
      mark(@transaction.id)
    end
    assert_response :conflict

    body = JSON.parse(response.body)
    assert_equal "conflict", body["error"]
    assert_equal I18n.t("recurring_transactions.already_covered"), body["message"]
  end

  test "answers 409 when a concurrent request created the same series" do
    RecurringTransaction.stubs(:create_from_transaction).raises(ActiveRecord::RecordNotUnique)

    mark(@transaction.id)
    assert_response :conflict

    body = JSON.parse(response.body)
    assert_equal "conflict", body["error"]
    assert_equal I18n.t("recurring_transactions.already_exists"), body["message"]
  end

  test "answers 422 when the series is invalid" do
    invalid_series = RecurringTransaction.new
    invalid_series.errors.add(:amount, :blank)
    RecurringTransaction.stubs(:create_from_transaction).raises(ActiveRecord::RecordInvalid.new(invalid_series))

    mark(@transaction.id)
    assert_response :unprocessable_entity

    body = JSON.parse(response.body)
    assert_equal "validation_failed", body["error"]
    assert_equal invalid_series.errors.full_messages, body["errors"]
  end

  # Clients take a 404 without the not_found code for a server lacking the endpoint.
  test "answers 404 with the not_found code for a missing transaction" do
    [ SecureRandom.uuid, "not-a-uuid" ].each do |id|
      mark(id)
      assert_response :not_found
      assert_equal "not_found", JSON.parse(response.body)["error"]
    end
  end

  test "does not find another family's transaction" do
    other_account = families(:empty).accounts.create!(name: "Other", balance: 0, currency: "USD", accountable: Depository.new)
    other_transaction = create_transaction(account: other_account).transaction

    assert_no_difference -> { RecurringTransaction.count } do
      mark(other_transaction.id)
    end
    assert_response :not_found
    assert_equal "not_found", JSON.parse(response.body)["error"]
  end

  test "a read-only share cannot mark, even with a read_write key" do
    viewer = User.create!(family: @family, email: "viewer-#{SecureRandom.hex(4)}@example.com",
                          password: "password123", password_confirmation: "password123", role: "member")
    @account.update!(owner: @user)
    AccountShare.create!(account: @account, user: viewer, permission: "read_only")

    assert_no_difference -> { RecurringTransaction.count } do
      mark(@transaction.id, api_key: create_api_key(viewer, scopes: [ "read_write" ]))
    end
    assert_response :forbidden
    assert_equal "forbidden", JSON.parse(response.body)["error"]
  end

  test "a read-only key cannot mark" do
    assert_no_difference -> { RecurringTransaction.count } do
      mark(@transaction.id, api_key: @read_only_api_key)
    end
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body)["error"]
  end

  test "requires authentication" do
    post mark_as_recurring_api_v1_transaction_url(@transaction)
    assert_response :unauthorized
  end

  private

    def mark(transaction_id, api_key: @api_key)
      post mark_as_recurring_api_v1_transaction_url(transaction_id), headers: api_headers(api_key)
    end

    def create_api_key(user, scopes:, source: "web")
      api_key = ApiKey.create!(user: user, name: "Test #{scopes.first} key", scopes: scopes, source: source,
                               display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end
end
