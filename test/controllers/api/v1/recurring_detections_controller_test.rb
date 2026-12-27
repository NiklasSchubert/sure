# frozen_string_literal: true

require "test_helper"

class Api::V1::RecurringDetectionsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
  end

  # The web lets everybody in the family do this
  test "an admin, a member and a guest switch recurring transactions off and on" do
    [ @user, users(:family_member), family_guest ].each do |user|
      key = create_api_key(user)
      [ false, true ].each do |enabled|
        patch api_v1_recurring_detection_url, params: { enabled: enabled }, headers: api_headers(key), as: :json
        assert_response :success
        assert_equal !enabled, @family.reload.recurring_transactions_disabled?

        get api_v1_recurring_detection_url, headers: api_headers(key)
        assert_equal({ "enabled" => enabled }, response.parsed_body)
      end
    end
  end

  test "refuses anything but true and false" do
    patch api_v1_recurring_detection_url, params: { enabled: "off" }, headers: api_headers(create_api_key(@user)), as: :json

    assert_api_error :unprocessable_entity, "validation_failed"
    assert_not @family.reload.recurring_transactions_disabled?
  end

  test "detects patterns and says how many it found" do
    RecurringTransaction::Pipeline.any_instance.expects(:run!).with(backfill: true).returns(3)

    post identify_api_v1_recurring_detection_url, headers: api_headers(create_api_key(@user))

    assert_response :success
    assert_equal({ "identified_count" => 3 }, response.parsed_body)
  end

  test "tells when a detection is already running" do
    RecurringTransaction::Pipeline.any_instance.stubs(:run_with_lock!).returns(nil)

    post identify_api_v1_recurring_detection_url, headers: api_headers(create_api_key(@user))

    assert_api_error :conflict, "already_running"
  end

  test "cleans up what has not come for a long time" do
    @family.recurring_transactions.destroy_all
    stale = @family.recurring_transactions.create!(
      name: "Old gym", amount: 20, currency: "USD", expected_day_of_month: 5,
      last_occurrence_date: 8.months.ago.to_date, next_expected_date: 7.months.ago.to_date, status: "active"
    )

    post cleanup_api_v1_recurring_detection_url, headers: api_headers(create_api_key(@user))

    assert_response :success
    assert_equal({ "cleaned_up_count" => 1 }, response.parsed_body)
    assert_not stale.reload.active?
  end

  test "needs a key, and the write scope to change anything" do
    get api_v1_recurring_detection_url
    assert_response :unauthorized

    headers = api_headers(create_api_key(@user, "read"))
    patch api_v1_recurring_detection_url, params: { enabled: false }, headers: headers, as: :json
    assert_api_error :forbidden, "insufficient_scope"
    post identify_api_v1_recurring_detection_url, headers: headers
    assert_api_error :forbidden, "insufficient_scope"
    post cleanup_api_v1_recurring_detection_url, headers: headers
    assert_api_error :forbidden, "insufficient_scope"
  end
end
