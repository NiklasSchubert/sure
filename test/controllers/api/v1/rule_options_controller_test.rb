# frozen_string_literal: true

require "test_helper"

class Api::V1::RuleOptionsControllerTest < ActionDispatch::IntegrationTest
  include RuleApiTestHelper

  setup { set_up_api_keys }

  test "show lists what a rule can contain" do
    group = @family.rule_groups.create!(name: "Food")
    Ai.stubs(:available?).returns(false)

    get api_v1_rule_options_url, headers: @read_only_headers

    assert_response :success
    data = response.parsed_body["data"]
    conditions = data["conditions"].index_by { |condition| condition["condition_type"] }
    assert_equal Rule::Registry::TransactionResource.condition_filter_keys, conditions.keys
    assert_equal "number", conditions["transaction_amount"]["value_type"]
    needs_value = conditions["transaction_name"]["operators"].to_h { |operator| operator.values_at("value", "needs_value") }
    assert_equal [ true, false ], needs_value.values_at("like", "is_null")
    assert_equal %w[income expense transfer], conditions["transaction_type"]["choices"].pluck("value")
    assert_includes conditions["transaction_category"]["choices"], { "value" => categories(:food_and_drink).id, "label" => categories(:food_and_drink).name }

    actions = data["actions"].index_by { |action| action["action_type"] }
    assert_equal "multi_select", actions["set_transaction_tags"]["value_type"]
    assert_not_includes actions.keys, "auto_categorize"
    assert_equal [ 2, 20, %w[fixed percentage] ], data["split"].values_at("min_rows", "max_rows", "types")
    assert_equal [ { "id" => group.id, "name" => "Food" } ], data["rule_groups"]
  end

  test "show offers only accounts the user can see as a condition" do
    get api_v1_rule_options_url, headers: member_headers

    accounts = response.parsed_body["data"]["conditions"].find { |condition| condition["condition_type"] == "transaction_account" }
    assert_equal @family.accounts.accessible_by(users(:family_member)).pluck(:id).sort, accounts["choices"].pluck("value").sort
  end

  test "guests cannot open the form on the web either" do
    get api_v1_rule_options_url, headers: guest_headers
    assert_response :forbidden

    get api_v1_rule_options_url
    assert_response :unauthorized
  end
end
