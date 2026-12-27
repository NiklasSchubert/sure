# frozen_string_literal: true

require "test_helper"

class Api::V1::RuleApplicationsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper
  include RuleApiTestHelper

  setup do
    set_up_api_keys
    @family.rules.destroy_all
    @coffee = create_transaction(name: "Zxq coffee", amount: 4.5, account: accounts(:depository))
    @tea = create_transaction(name: "Zxq tea", amount: 3, account: accounts(:depository))
  end

  test "preview shows what unsaved conditions match" do
    assert_no_difference [ "Rule.count", "Rule::Condition.count" ] do
      preview conditions: [ name_like("zxq") ]
    end

    assert_response :success
    data = response.parsed_body["data"]
    assert_equal [ 2, 2 ], data.values_at("match_count", "visible_match_count")
    coffee = data["sample"].find { |match| match["id"] == @coffee.entryable_id }
    assert_equal [ "Zxq coffee", "4.5", @coffee.account.name ], coffee.values_at("name", "amount_decimal", "account_name")
  end

  test "preview of a saved rule applies the changes without saving them" do
    rule = create_rule(text: "zxq coffee")
    removed = rule.conditions.create!(condition_type: "transaction_amount", operator: ">", value: "1000")
    kept = rule.conditions.where.not(id: removed.id).sole

    post preview_api_v1_rule_url(rule), params: { rule: { conditions: [ { id: kept.id, value: "zxq" } ] } }, headers: @headers, as: :json

    assert_response :success
    assert_equal 2, response.parsed_body.dig("data", "match_count")
    assert_equal "zxq coffee", kept.reload.value
    assert Rule::Condition.exists?(removed.id)
  end

  test "preview reads groups and the effective date" do
    create_transaction(name: "Zxq coffee", date: 1.year.ago.to_date, account: accounts(:depository))
    either = { condition_type: "compound", operator: "or", sub_conditions: [ name_like("zxq coffee"), name_like("zxq tea") ] }

    preview conditions: [ either ]
    assert_equal 3, response.parsed_body.dig("data", "match_count")

    preview conditions: [ either ], effective_date: 1.month.ago.to_date.iso8601
    assert_equal 2, response.parsed_body.dig("data", "match_count")
  end

  test "preview refuses invalid conditions" do
    [ [ name_like("") ], [ name_like("x").merge(operator: ">") ], [ name_like("(").merge(operator: "matches_regex") ], "x" ].each do |conditions|
      preview conditions: conditions
      assert_unprocessable
    end
  end

  test "preview only names transactions in accounts the user can see" do
    hidden = @family.accounts.where.not(id: @family.accounts.accessible_by(users(:family_member)).select(:id)).first!
    create_transaction(name: "Hidden wxy", account: hidden)

    preview conditions: [ name_like("hidden wxy") ], headers: member_headers

    data = response.parsed_body["data"]
    assert_equal [ 1, 0, [] ], data.values_at("match_count", "visible_match_count", "sample")
  end

  test "a pattern that takes too long leaves the count open" do
    Rule.any_instance.stubs(:matching_resources).raises(Rule::SafeRegex::TimeoutError)

    preview conditions: [ name_like("zxq").merge(operator: "matches_regex") ]

    assert_response :success
    assert_equal [ nil, [] ], response.parsed_body["data"].values_at("match_count", "sample")
  end

  test "confirm tells what running the rule would touch" do
    create_rule(text: "above", active: true)
    create_rule(text: "off", active: false)
    rule = create_rule(text: "zxq")

    get confirm_api_v1_rule_url(rule), headers: @read_only_headers

    assert_response :success
    assert_equal [ 2, 1, nil ], response.parsed_body["data"].values_at("match_count", "active_rules_above_count", "ai_estimate")
    assert_not rule.reload.active?
  end

  test "confirm estimates what the AI costs" do
    rule = create_rule(text: "zxq", action: { action_type: "auto_categorize" })
    Rule::AutoCategorizeEstimate.expects(:for).with(@family, transaction_count: 2).twice
      .returns(Rule::AutoCategorizeEstimate.new(model: "some-model", cost: BigDecimal("0.0123")))

    get confirm_api_v1_rule_url(rule), headers: @headers
    assert_equal({ "model" => "some-model", "cost_usd" => "0.0123" }, response.parsed_body.dig("data", "ai_estimate"))

    get confirm_all_api_v1_rules_url, headers: @headers
    assert_equal "some-model", response.parsed_body.dig("data", "ai_estimate", "model")
  end

  test "apply switches the rule on and runs it over values set by hand" do
    rule = create_rule

    assert_enqueued_with(job: RuleJob, args: [ rule, { ignore_attribute_locks: true } ]) do
      post apply_api_v1_rule_url(rule), headers: @headers
    end

    assert_response :accepted
    assert rule.reload.active?
  end

  test "apply queues nothing for an email rule that stayed off" do
    rule = create_rule(action: { action_type: "send_email_notification" })
    Rule.any_instance.stubs(:matching_transaction_ids).raises(Rule::SafeRegex::TimeoutError)

    assert_no_enqueued_jobs(only: RuleJob) do
      post apply_api_v1_rule_url(rule), headers: @headers
    end

    assert_unprocessable("notification_baseline_timed_out")
    assert_not rule.reload.active?
  end

  test "confirm all counts each transaction once" do
    create_rule(text: "zxq")
    create_rule(text: "zxq coffee")

    get confirm_all_api_v1_rules_url, headers: @read_only_headers

    assert_response :success
    assert_equal [ 2, 2, nil ], response.parsed_body["data"].values_at("rules_count", "match_count", "ai_estimate")
  end

  test "apply all runs every rule" do
    assert_enqueued_with(job: ApplyAllRulesJob, args: [ @family ]) do
      post apply_all_api_v1_rules_url, headers: @headers
    end
    assert_response :accepted
  end

  test "clear AI cache queues the reset and logs who asked" do
    assert_enqueued_with(job: ClearAiCacheJob, args: [ @family ]) do
      post clear_ai_cache_api_v1_rules_url, headers: @headers
    end

    assert_response :accepted
    entry = DebugLogEntry.where(category: ClearAiCacheJob::DEBUG_CATEGORY).sole
    assert_equal [ "AI cache reset requested from the API", @user ], [ entry.message, entry.user ]
  end

  test "rules of other families are unknown" do
    [ foreign_rule.id, "not-a-uuid" ].each do |id|
      get confirm_api_v1_rule_url(id), headers: @headers
      assert_response :not_found
      post apply_api_v1_rule_url(id), headers: @headers
      assert_response :not_found
      post preview_api_v1_rule_url(id), params: { rule: { conditions: [] } }, headers: @headers, as: :json
      assert_response :not_found
    end
  end

  test "guests can neither preview nor confirm" do
    rule = create_rule

    [
      -> { preview conditions: [ name_like("zxq") ], headers: guest_headers },
      -> { get confirm_api_v1_rule_url(rule), headers: guest_headers },
      -> { get confirm_all_api_v1_rules_url, headers: guest_headers }
    ].each do |request|
      request.call
      assert_response :forbidden
    end
  end

  test "members can run rules" do
    post apply_api_v1_rule_url(create_rule), headers: member_headers
    assert_response :accepted
  end

  test "read-only keys, guests and strangers cannot run rules" do
    rule = create_rule

    assert_no_enqueued_jobs(only: [ RuleJob, ApplyAllRulesJob, ClearAiCacheJob ]) do
      assert_writes_refused(
        ->(headers) { post apply_api_v1_rule_url(rule), headers: headers },
        ->(headers) { post apply_all_api_v1_rules_url, headers: headers },
        ->(headers) { post clear_ai_cache_api_v1_rules_url, headers: headers }
      )
    end
    assert_not rule.reload.active?
  end

  private

    def name_like(text)
      { condition_type: "transaction_name", operator: "like", value: text }
    end

    def preview(headers: @read_only_headers, **attributes)
      post preview_api_v1_rules_url, params: { rule: attributes }, headers: headers, as: :json
    end
end
