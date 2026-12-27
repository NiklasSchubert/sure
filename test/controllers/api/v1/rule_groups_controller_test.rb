# frozen_string_literal: true

require "test_helper"

class Api::V1::RuleGroupsControllerTest < ActionDispatch::IntegrationTest
  include RuleApiTestHelper

  setup do
    set_up_api_keys
    @group = @family.rule_groups.create!(name: "Food")
  end

  test "create adds a group at the end of the list" do
    add "Travel"

    assert_response :created
    group = @family.rule_groups.find_by!(name: "Travel")
    assert_equal({ "id" => group.id, "name" => "Travel" }, response.parsed_body)
    assert_equal "group:#{group.id}", Rule::Layout.new(@family).items.last.key
  end

  test "names must be there and unique" do
    other = @family.rule_groups.create!(name: "Travel")

    [ "", "Food", "a\0b" ].each do |name|
      assert_no_difference("RuleGroup.count") { add name }
      assert_unprocessable
      rename other, name
      assert_unprocessable
    end
    assert_equal "Travel", other.reload.name
  end

  test "create answers 422 when another request takes the name first" do
    RuleGroup.any_instance.stubs(:valid?).returns(true)

    assert_no_difference("RuleGroup.count") { add "Food" }
    assert_unprocessable
  end

  test "update renames" do
    rename @group, "Groceries"

    assert_response :success
    assert_equal "Groceries", @group.reload.name
  end

  test "delete keeps the rules" do
    rule = create_rule(rule_group: @group)

    delete api_v1_rule_group_url(@group), headers: @headers

    assert_response :no_content
    assert_not RuleGroup.exists?(@group.id)
    assert_nil rule.reload.rule_group_id
  end

  test "reorder sets the order inside the group" do
    rules = [ create_rule(rule_group: @group), create_rule(rule_group: @group) ]

    reorder rules.reverse.map(&:id)
    assert_response :no_content
    assert_equal rules.reverse, @group.rules.ordered.to_a

    reorder [ rules.first.id ]
    assert_unprocessable("layout_changed")
    assert_equal rules.reverse, @group.rules.ordered.to_a
  end

  test "activation switches every rule and names those that stayed" do
    rule = create_rule(rule_group: @group)
    broken = create_rule(rule_group: @group)
    broken.actions.delete_all

    activate true

    assert_response :success
    assert_equal [ broken.id ], response.parsed_body["unchanged_rule_ids"]
    assert_equal [ true, false ], [ rule.reload.active?, broken.reload.active? ]

    activate nil
    assert_unprocessable
  end

  test "groups of other families are unknown" do
    foreign = families(:empty).rule_groups.create!(name: "Foreign")

    rename foreign, "Taken over"
    assert_response :not_found
    delete api_v1_rule_group_url(foreign), headers: @headers
    assert_response :not_found
    activate true, group: foreign
    assert_response :not_found
    assert_equal "Foreign", foreign.reload.name
  end

  test "members can change groups" do
    add "Travel", headers: member_headers

    assert_response :created
  end

  test "read-only keys, guests and strangers cannot write" do
    assert_writes_refused(
      ->(headers) { add "Travel", headers: headers },
      ->(headers) { rename @group, "Travel", headers: headers },
      ->(headers) { delete api_v1_rule_group_url(@group), headers: headers },
      ->(headers) { reorder [ SecureRandom.uuid ], headers: headers },
      ->(headers) { activate true, headers: headers }
    )
    assert_equal "Food", @group.reload.name
  end

  private

    def add(name, headers: @headers)
      post api_v1_rule_groups_url, params: { rule_group: { name: name } }, headers: headers, as: :json
    end

    def rename(group, name, headers: @headers)
      patch api_v1_rule_group_url(group), params: { rule_group: { name: name } }, headers: headers, as: :json
    end

    def reorder(rule_ids, headers: @headers)
      patch reorder_api_v1_rule_group_url(@group), params: { rule_ids: rule_ids }, headers: headers, as: :json
    end

    def activate(active, group: @group, headers: @headers)
      patch activation_api_v1_rule_group_url(group), params: { active: active }, headers: headers, as: :json
    end
end
