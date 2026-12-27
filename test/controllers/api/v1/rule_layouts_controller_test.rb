# frozen_string_literal: true

require "test_helper"

class Api::V1::RuleLayoutsControllerTest < ActionDispatch::IntegrationTest
  include RuleApiTestHelper

  setup do
    set_up_api_keys
    @family.rules.destroy_all
    @group = @family.rule_groups.create!(name: "Food")
    @first = create_rule(name: "First")
    @grouped = create_rule(name: "Grouped", rule_group: @group)
  end

  test "show lists groups and rules in the order they run" do
    get api_v1_rule_layout_url, headers: @read_only_headers

    assert_response :success
    data = response.parsed_body["data"]
    assert data["can_edit"]
    assert_equal [ "group:#{@group.id}", "rule:#{@first.id}" ], data["items"].pluck("key")
    assert_equal [ { "id" => @group.id, "name" => "Food" }, nil ], data["items"].pluck("group")
    assert_equal [ [ "Grouped" ], [ "First" ] ], data["items"].map { |item| item["rules"].pluck("name") }
  end

  test "show names the choices a rule refers to" do
    category = categories(:food_and_drink)
    rule = create_rule(action: { action_type: "set_transaction_category", value: category.id })
    rule.conditions.create!(condition_type: "transaction_category", operator: "=", value: category.id)

    get api_v1_rule_layout_url, headers: @headers

    shown = response.parsed_body["data"]["items"].flat_map { |item| item["rules"] }.find { |listed| listed["id"] == rule.id }
    assert_equal category.name, shown["actions"].sole["value_label"]
    assert_equal [ "coffee", category.name ].sort, shown["conditions"].pluck("value_label").sort
  end

  test "show runs the same number of queries for more rules" do
    category = categories(:food_and_drink)
    create_rule(action: { action_type: "set_transaction_category", value: category.id })
    get api_v1_rule_layout_url, headers: @headers
    before = count_queries { get api_v1_rule_layout_url, headers: @headers }

    3.times { create_rule(action: { action_type: "set_transaction_category", value: category.id }) }

    assert_equal before, count_queries { get api_v1_rule_layout_url, headers: @headers }
  end

  test "guests see the list but cannot edit" do
    get api_v1_rule_layout_url, headers: guest_headers

    assert_response :success
    assert_equal false, response.parsed_body["data"]["can_edit"]
  end

  test "update saves the order" do
    keys = [ "rule:#{@first.id}", "group:#{@group.id}" ]

    patch api_v1_rule_layout_url, params: { items: keys }, headers: @headers, as: :json

    assert_response :success
    assert_equal keys, response.parsed_body["data"]["items"].pluck("key")
    assert_equal keys, Rule::Layout.new(@family).items.map(&:key)
  end

  test "update refuses a list that is out of date" do
    [ [ "rule:#{@first.id}" ], [ "rule:#{@first.id}", "group:#{@group.id}", "rule:#{foreign_rule.id}" ] ].each do |keys|
      assert_no_changes -> { Rule::Layout.new(@family).items.map(&:key) } do
        patch api_v1_rule_layout_url, params: { items: keys }, headers: @headers, as: :json
      end
      assert_unprocessable("layout_changed")
    end
  end

  test "read-only keys, guests and strangers cannot reorder" do
    assert_writes_refused(
      ->(headers) { patch api_v1_rule_layout_url, params: { items: [ "rule:#{@first.id}" ] }, headers: headers, as: :json }
    )

    get api_v1_rule_layout_url
    assert_response :unauthorized
  end

  private

    def count_queries(&block)
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
      count
    end
end
