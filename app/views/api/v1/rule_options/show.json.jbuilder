# frozen_string_literal: true

split_action = Rule::ActionExecutor::SplitTransaction

json.data do
  json.conditions @rule.condition_filters do |filter|
    json.condition_type filter.key
    json.label filter.label
    json.value_type filter.type
    json.operators filter.operators do |label, operator|
      json.value operator
      json.label label
      json.needs_value Rule::ConditionFilter::VALUELESS_OPERATORS.exclude?(operator)
    end
    json.choices do
      json.partial! "api/v1/rule_options/choices", choices: filter.options
    end
  end
  json.compound_operators Rule::Editor::COMPOUND_OPERATORS

  json.actions @rule.action_executors do |executor|
    json.action_type executor.key
    json.label executor.label
    json.value_type executor.type
    json.choices do
      json.partial! "api/v1/rule_options/choices", choices: executor.options
    end
  end

  json.split do
    json.types split_action::TYPES
    json.min_rows split_action::MIN_SPLITS
    json.max_rows split_action::MAX_SPLITS
    json.merchants do
      json.partial! "api/v1/rule_options/choices", choices: @split_executor.merchant_options
    end
  end

  json.rule_groups @rule_groups do |group|
    json.id group.id
    json.name group.name
  end
end
