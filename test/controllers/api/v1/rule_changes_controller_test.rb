# frozen_string_literal: true

require "test_helper"

class Api::V1::RuleChangesControllerTest < ActionDispatch::IntegrationTest
  include RuleApiTestHelper

  setup do
    set_up_api_keys
    @category = categories(:food_and_drink)
  end

  test "create saves every part of a rule" do
    group = @family.rule_groups.create!(name: "Food")
    tag = @family.tags.first

    assert_difference -> { @family.rules.count }, 1 do
      add name: "Lunch", effective_date: "2026-01-02", stop_processing: true, apply_immediately: true, rule_group_id: group.id,
          conditions: [
            { condition_type: "transaction_amount", operator: ">", value: 5 },
            { condition_type: "compound", operator: "or", sub_conditions: [
              { condition_type: "transaction_name", operator: "like", value: "bakery" },
              { condition_type: "transaction_category", operator: "is_null" }
            ] }
          ],
          actions: [
            { action_type: "set_transaction_category", value: @category.id },
            { action_type: "set_transaction_tags", value: [ tag.id ] }
          ]
    end

    assert_response :created
    body = response.parsed_body
    assert_equal false, body["notification_baseline_timed_out"]
    rule = body["data"]
    assert_equal [ "Lunch", "2026-01-02", true, true, false, group.id ],
                 rule.values_at("name", "effective_date", "stop_processing", "apply_immediately", "active", "rule_group_id")
    amount, compound = rule["conditions"].sort_by { |condition| condition["condition_type"] }.reverse
    assert_equal [ ">", "5" ], amount.values_at("operator", "value")
    assert_equal "or", compound["operator"]
    assert_equal %w[bakery], compound["sub_conditions"].filter_map { |condition| condition["value"] }
    labels = rule["actions"].to_h { |action| [ action["action_type"], action["value_label"] ] }
    assert_equal({ "set_transaction_category" => @category.name, "set_transaction_tags" => tag.name }, labels)
  end

  test "create puts the rule into a new group" do
    add(**minimal, new_rule_group_name: "Travel")

    assert_response :created
    assert_equal "Travel", @family.rules.find(response.parsed_body.dig("data", "id")).rule_group.name
  end

  test "create saves a split" do
    add conditions: minimal[:conditions], actions: [ { action_type: "split_transaction", split_rows: [
      { type: "percentage", name: "Mine", share: "60", category_id: @category.id, merchant_id: nil, tag_ids: [] },
      { type: "percentage", name: "Yours", share: "40" }
    ] } ]

    assert_response :created
    splits = JSON.parse(response.parsed_body.dig("data", "actions", 0, "value"))["splits"]
    assert_equal [ [ "Mine", "60", @category.id ], [ "Yours", "40", nil ] ], splits.map { |split| split.values_at("name", "share", "category_id") }
  end

  test "create refuses what the web's form does not offer" do
    foreign_category = families(:empty).categories.create!(name: "Foreign", color: "#111111", lucide_icon: "star")
    condition = { condition_type: "transaction_name", operator: "like", value: "x" }
    action = { action_type: "set_transaction_name", value: "X" }
    Ai.stubs(:available?).returns(false)

    {
      "unknown condition" => { conditions: [ condition.merge(condition_type: "moon_phase") ], actions: [ action ] },
      "operator of another type" => { conditions: [ condition.merge(operator: ">") ], actions: [ action ] },
      "missing value" => { conditions: [ condition.except(:value) ], actions: [ action ] },
      "text for a number" => { conditions: [ { condition_type: "transaction_amount", operator: "=", value: "12abc" } ], actions: [ action ] },
      "foreign choice" => { conditions: [ { condition_type: "transaction_category", operator: "=", value: foreign_category.id } ], actions: [ action ] },
      "bad pattern" => { conditions: [ condition.merge(operator: "matches_regex", value: "(") ], actions: [ action ] },
      "empty group" => { conditions: [ { condition_type: "compound", operator: "and", sub_conditions: [] } ], actions: [ action ] },
      "group operator" => { conditions: [ { condition_type: "compound", operator: "xor", sub_conditions: [ condition ] } ], actions: [ action ] },
      "bad part of a group" => { conditions: [ { condition_type: "compound", operator: "or", sub_conditions: [ condition.merge(operator: ">") ] } ], actions: [ action ] },
      "nested group" => { conditions: [ { condition_type: "compound", operator: "or", sub_conditions: [ { condition_type: "compound", operator: "and" } ] } ], actions: [ action ] },
      "no action" => { conditions: [ condition ], actions: [] },
      "unknown action" => { conditions: [ condition ], actions: [ { action_type: "explode" } ] },
      "action not offered" => { conditions: [ condition ], actions: [ { action_type: "auto_categorize" } ] },
      "action without value" => { conditions: [ condition ], actions: [ { action_type: "set_transaction_name", value: "" } ] },
      "foreign action choice" => { conditions: [ condition ], actions: [ { action_type: "set_transaction_category", value: foreign_category.id } ] },
      "foreign tag" => { conditions: [ condition ], actions: [ { action_type: "set_transaction_tags", value: [ SecureRandom.uuid ] } ] },
      "same action twice" => { conditions: [ condition ], actions: [ action, action ] },
      "shares off 100" => { conditions: [ condition ], actions: [ { action_type: "split_transaction", split_rows: [
        { type: "percentage", name: "A", share: "50" }, { type: "percentage", name: "B", share: "40" }
      ] } ] },
      "malformed conditions" => { conditions: "x", actions: [ action ] },
      "malformed condition" => { conditions: [ "x" ], actions: [ action ] },
      "malformed sub-conditions" => { conditions: [ { condition_type: "compound", operator: "or", sub_conditions: { a: 1 } } ], actions: [ action ] },
      "bad date" => { effective_date: "2026-02-30", conditions: [ condition ], actions: [ action ] },
      "null byte" => { name: "a\0b", conditions: [ condition ], actions: [ action ] },
      "foreign group" => { rule_group_id: families(:empty).rule_groups.create!(name: "Foreign").id, conditions: [ condition ], actions: [ action ] }
    }.each do |name, attributes|
      assert_no_difference [ "Rule.count", "Rule::Condition.count", "RuleGroup.count" ], name do
        add(**attributes)
      end
      assert_unprocessable
    end
  end

  test "create answers 400 without a rule" do
    post api_v1_rules_url, params: {}, headers: @headers, as: :json

    assert_response :bad_request
  end

  test "update changes only what is sent" do
    rule = create_rule(name: "Coffee", effective_date: "2026-01-01")

    change rule, active: true

    assert_response :success
    rule.reload
    assert rule.active?
    assert_equal [ "Coffee", Date.new(2026, 1, 1), 1, 1 ], [ rule.name, rule.effective_date, rule.conditions.count, rule.actions.count ]
  end

  test "update replaces lists and keeps the records whose id is sent" do
    rule = create_rule
    kept = rule.conditions.first
    removed = rule.conditions.create!(condition_type: "transaction_name", operator: "like", value: "old")
    action = rule.actions.first

    change rule, conditions: [ { id: kept.id, value: "espresso" }, { condition_type: "transaction_type", operator: "=", value: "expense" } ],
                 actions: [ { id: action.id } ]

    assert_response :success
    assert_equal [ "espresso", "like" ], kept.reload.slice(:value, :operator).values
    assert_not Rule::Condition.exists?(removed.id)
    assert_equal %w[transaction_name transaction_type], rule.reload.conditions.map(&:condition_type).sort
    assert_equal [ action ], rule.actions.to_a
  end

  test "update replaces the conditions inside a group" do
    rule = create_rule
    compound = rule.conditions.create!(condition_type: "compound", operator: "or", sub_conditions_attributes: [
      { condition_type: "transaction_name", operator: "like", value: "kept" },
      { condition_type: "transaction_name", operator: "like", value: "removed" }
    ])
    kept = compound.sub_conditions.find_by!(value: "kept")

    change rule, conditions: [ { id: compound.id, operator: "and", sub_conditions: [
      { id: kept.id }, { condition_type: "transaction_name", operator: "like", value: "new" }
    ] } ]

    assert_response :success
    assert_equal [ compound ], rule.reload.conditions.to_a
    assert_equal "and", compound.reload.operator
    assert_equal %w[kept new], compound.sub_conditions.map(&:value).sort
    assert_includes compound.sub_conditions, kept

    change rule, conditions: [ { id: compound.id, sub_conditions: [] } ]
    assert_unprocessable
    assert_equal 2, compound.sub_conditions.reload.size
  end

  test "update keeps a choice the user cannot see and refuses to pick it anew" do
    hidden = @family.accounts.where.not(id: @family.accounts.accessible_by(users(:family_member)).select(:id)).first!
    rule = create_rule
    condition = rule.conditions.create!(condition_type: "transaction_account", operator: "=", value: hidden.id)

    change rule, name: "Renamed", conditions: [ { id: condition.id, condition_type: "transaction_account", operator: "=", value: hidden.id } ], headers: member_headers
    assert_response :success
    shown = response.parsed_body.dig("data", "conditions", 0)
    assert_equal [ hidden.id, nil ], shown.values_at("value", "value_label")

    change rule, conditions: [ { condition_type: "transaction_account", operator: "=", value: hidden.id } ], headers: member_headers
    assert_unprocessable
  end

  test "update answers 422 for a part of another rule" do
    rule = create_rule
    other = create_rule(text: "tea")

    [ { conditions: [ { id: other.conditions.first.id } ] }, { actions: [ { id: other.actions.first.id } ] } ].each do |attributes|
      change rule, **attributes
      assert_unprocessable
    end
    assert_equal [ 1, 1 ], [ other.conditions.count, rule.conditions.count ]
  end

  test "update refuses to replace parts that changed meanwhile" do
    changes = {
      "added condition" => ->(rule) { rule.conditions.create!(condition_type: "transaction_type", operator: "=", value: "expense") },
      "changed condition" => ->(rule) { rule.conditions.first.update_columns(value: "tea") },
      "added sub-condition" => ->(rule) { rule.conditions.find_by!(condition_type: "compound").sub_conditions.create!(condition_type: "transaction_name", operator: "like", value: "x") },
      "added action" => ->(rule) { rule.actions.create!(action_type: "exclude_transaction") }
    }
    changes.each do |name, change_on_web|
      rule = create_rule
      rule.conditions.create!(condition_type: "compound", operator: "or", sub_conditions_attributes: [ { condition_type: "transaction_name", operator: "like", value: "y" } ])
      get api_v1_rule_url(rule), headers: @headers
      version = response.parsed_body.dig("data", "definition_version")
      change_on_web.call(rule)

      [ { actions: [ { action_type: "set_transaction_name", value: "New" } ] }, { conditions: [] } ].each do |attributes|
        assert_no_difference [ "Rule::Condition.count", "Rule::Action.count" ], name do
          change rule, definition_version: version, **attributes
        end
        assert_response :conflict, name
        assert_equal "rule_changed", response.parsed_body["error"]
      end
    end
  end

  test "update takes a version that only the switch or the name outdated" do
    rule = create_rule
    version = rule.reload.definition_version
    rule.update!(active: true, name: "Renamed")

    change rule, conditions: [], definition_version: version

    assert_response :success
    assert_not_equal version, response.parsed_body.dig("data", "definition_version")
    assert_empty rule.reload.conditions
  end

  test "update of parts needs a version" do
    rule = create_rule

    patch api_v1_rule_url(rule), params: { rule: { conditions: [] } }, headers: @headers, as: :json

    assert_unprocessable
    assert_equal 1, rule.conditions.count
  end

  test "update compares the version with what another request saved before the lock" do
    rule = create_rule
    version = rule.reload.definition_version
    Rule.define_method(:lock!) do |*args|
      Rule::Condition.where(rule_id: id).update_all(value: "tea")
      super(*args)
    end

    change rule, actions: [ { action_type: "exclude_transaction" } ], definition_version: version

    assert_response :conflict
    assert_equal %w[set_transaction_name], rule.actions.reload.map(&:action_type)
  ensure
    Rule.remove_method(:lock!)
  end

  test "update of the conditions checks a fixed split" do
    rule = @family.rules.new(resource_type: "transaction")
    rule.conditions.build(condition_type: "transaction_amount", operator: "=", value: "10")
    rule.actions.build(action_type: "split_transaction", split_rows: [ { type: "fixed", name: "A", share: "4" }, { type: "fixed", name: "B", share: "6" } ])
    rule.save!
    condition = rule.conditions.first

    [ [], [ { id: condition.id, value: "12" } ] ].each do |conditions|
      change rule, conditions: conditions
      assert_unprocessable
    end
    assert_equal "10", condition.reload.value

    change rule, conditions: [ { id: condition.id }, { condition_type: "transaction_type", operator: "=", value: "expense" } ]
    assert_response :success
  end

  test "null in a list is refused, as it would empty the list" do
    rule = create_rule
    version = rule.reload.definition_version
    condition = { condition_type: "transaction_name", operator: "like", value: "tea" }

    [
      { conditions: [ nil ] },
      { conditions: [ condition, nil ] },
      { conditions: [ { condition_type: "compound", operator: "or", sub_conditions: [ condition, nil ] } ] },
      { actions: [ { id: rule.actions.first.id }, nil ] }
    ].each do |attributes|
      change rule, definition_version: version, **attributes
      assert_unprocessable
    end

    patch api_v1_rule_url(rule), params: "rule[definition_version]=#{version}&rule[conditions][]", headers: @headers
    assert_unprocessable
    assert_equal %w[coffee], rule.reload.conditions.map(&:value)
  end

  test "update saves again when another request created the group at the same moment" do
    rule = create_rule
    is_first_save = true
    RuleGroup.define_method(:create_or_update) do |**options, &block|
      RuleGroup.insert!({ family_id: family_id, name: name, created_at: Time.current, updated_at: Time.current }) if is_first_save
      is_first_save = false
      super(**options, &block)
    end

    change rule, new_rule_group_name: "Travel"

    assert_response :success
    assert_equal "Travel", rule.reload.rule_group.name
  ensure
    RuleGroup.remove_method(:create_or_update)
  end

  test "update says when an email rule stayed off" do
    rule = create_rule(action: { action_type: "send_email_notification" })
    Rule.any_instance.stubs(:matching_transaction_ids).raises(Rule::SafeRegex::TimeoutError)

    change rule, active: true

    assert_response :success
    assert_equal [ true, false ], [ response.parsed_body["notification_baseline_timed_out"], response.parsed_body.dig("data", "active") ]
  end

  test "update keeps the baseline of an email action sent without its id" do
    rule = create_rule(action: { action_type: "send_email_notification" })
    NotificationDelivery.expects(:record_for).never

    change rule, actions: [ { action_type: "send_email_notification" } ]

    assert_response :success
  end

  test "delete removes one rule" do
    rule = create_rule

    delete api_v1_rule_url(rule), headers: @headers

    assert_response :no_content
    assert_not Rule.exists?(rule.id)
  end

  test "delete all removes the family's rules and groups" do
    create_rule
    @family.rule_groups.create!(name: "Food")
    foreign_rule

    delete destroy_all_api_v1_rules_url, headers: @headers

    assert_response :no_content
    assert_equal [ 0, 0 ], [ @family.rules.count, @family.rule_groups.count ]
    assert Rule.exists?(foreign_rule.id)
  end

  test "rules of other families are unknown" do
    [ foreign_rule.id, SecureRandom.uuid, "not-a-uuid" ].each do |id|
      patch api_v1_rule_url(id), params: { rule: { name: "Taken over" } }, headers: @headers, as: :json
      assert_response :not_found
      delete api_v1_rule_url(id), headers: @headers
      assert_response :not_found
    end
    assert_nil foreign_rule.reload.name
  end

  test "members can change rules" do
    add(**minimal, headers: member_headers)
    assert_response :created

    change create_rule, name: "Renamed", headers: member_headers
    assert_response :success
  end

  test "read-only keys, guests and strangers cannot write" do
    rule = create_rule

    assert_no_difference "Rule.count" do
      assert_writes_refused(
        ->(headers) { add(**minimal, headers: headers) },
        ->(headers) { change rule, name: "Renamed", headers: headers },
        ->(headers) { delete api_v1_rule_url(rule), headers: headers },
        ->(headers) { delete destroy_all_api_v1_rules_url, headers: headers }
      )
    end
    assert_nil rule.reload.name
  end

  private

    def minimal
      {
        conditions: [ { condition_type: "transaction_name", operator: "like", value: "tea" } ],
        actions: [ { action_type: "set_transaction_name", value: "Tea" } ]
      }
    end

    def add(headers: @headers, **attributes)
      post api_v1_rules_url, params: { rule: attributes }, headers: headers, as: :json
    end

    def change(rule, headers: @headers, **attributes)
      attributes[:definition_version] ||= Rule.find(rule.id).definition_version if attributes.key?(:conditions) || attributes.key?(:actions)
      patch api_v1_rule_url(rule), params: { rule: attributes }, headers: headers, as: :json
    end
end
