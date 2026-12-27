# frozen_string_literal: true

require "test_helper"

class Api::V1::AiUsagesControllerTest < ActionDispatch::IntegrationTest
  include SettingsApiTestHelper

  setup do
    LlmUsage.delete_all
    record_usage @family, estimated_cost: 1.5, created_at: 2.days.ago
    record_usage @family, estimated_cost: nil, model: "local", created_at: 3.days.ago
    record_usage @family, estimated_cost: 9, created_at: 60.days.ago
    record_usage families(:empty), estimated_cost: 7, created_at: 2.days.ago
  end

  test "sums up the last 30 days" do
    usage = usage_for(@admin)

    assert_equal [ Date.current.iso8601, (Date.current - 30.days).iso8601 ], usage.values_at("end_date", "start_date")
    assert_equal [ 2, 1, 1.5, 240 ], usage.values_at("total_calls", "calls_with_cost", "total_cost", "total_tokens")
    assert_equal [ { "name" => "Auto categorize", "cost" => 1.5 } ], usage["by_operation"]
    assert_equal [ { "name" => "gpt-4.1", "cost" => 1.5 } ], usage["by_model"]
    assert_equal [ [ "gpt-4.1", 1.5 ], [ "local", nil ] ], usage["calls"].map { |call| call.values_at("model", "estimated_cost") }
  end

  test "takes another period" do
    usage = usage_for(@admin, start_date: 61.days.ago.to_date, end_date: 59.days.ago.to_date)

    assert_equal [ 1, 9.0 ], usage.values_at("total_calls", "total_cost")
  end

  test "counts days back from the household's today" do
    @family.update!(timezone: "Pacific/Auckland")

    travel_to Time.utc(2026, 3, 31, 20) do
      record_usage @family, estimated_cost: 4, created_at: 5.minutes.ago
      usage = usage_for(@admin, days: 7)

      assert_equal [ "2026-03-25", "2026-04-01", 1, 4.0 ], usage.values_at("start_date", "end_date", "total_calls", "total_cost")
    end
  end

  test "keeps the provider's error text to itself" do
    record_usage @family, status: "failed", metadata: { error: "Incorrect API key sk-123" }, created_at: 1.day.ago

    assert_equal "failed", usage_for(@admin)["calls"].first["status"]
    assert_not_includes response.body, "sk-123"
  end

  test "refuses an impossible period" do
    [ { days: 0 }, { days: "week" }, { days: 99_999 }, { start_date: "yesterday" }, { end_date: "2026-02-31" }, { start_date: "2026-02-02", end_date: "2026-02-01" } ].each do |period|
      get "/api/v1/ai_usage", params: period, headers: key_headers(@admin, "read")
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "is for admins" do
    [ @member, @guest ].each do |user|
      get "/api/v1/ai_usage", headers: key_headers(user, "read")
      assert_api_error :forbidden, "forbidden"
    end
  end

  private

    def usage_for(user, **period)
      get "/api/v1/ai_usage", params: period, headers: key_headers(user, "read")
      assert_response :success
      response.parsed_body
    end

    def record_usage(family, **attributes)
      LlmUsage.create!(
        family: family, provider: "openai", model: "gpt-4.1", operation: "auto_categorize",
        prompt_tokens: 100, completion_tokens: 20, total_tokens: 120, **attributes
      )
    end
end
