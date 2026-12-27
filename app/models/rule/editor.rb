# Changes a rule by a definition as API clients send it. A list of conditions,
# sub-conditions or actions replaces the rule's own; an entry with the id of a
# current one changes that one, and may leave out what stays as it is.
#
# The rule form can only send what it offers. This checks the parts it changes
# against the same options, and leaves the others alone: a saved merchant or
# account may be one the current user cannot see.
class Rule::Editor
  COMPOUND_OPERATORS = %w[and or].freeze
  GROUP_ATTRIBUTES = %i[rule_group_id new_rule_group_name].freeze

  # The conditions or actions are no longer those the new ones were made from.
  OutdatedError = Class.new(StandardError)

  def initialize(rule)
    @rule = rule
  end

  # Assigns and saves. A list of conditions or actions drops what it leaves out,
  # so it needs the Rule#definition_version it was made from.
  #
  # @raise [OutdatedError]
  # @raise [ActiveRecord::RecordNotFound] when an id is not one of the rule's
  def update(attributes, definition_version:)
    replaces_definition = attributes.key?(:conditions) || attributes.key?(:actions)

    Rule.transaction do
      # Joining a group takes this lock too, and always before the rule's row.
      Rule.lock_positions!(rule.family) if GROUP_ATTRIBUTES.any? { |name| attributes.key?(name) }
      rule.lock!
      raise OutdatedError if replaces_definition && rule.definition_version != definition_version

      assign(attributes)
      save
    end
  end

  # @raise [ActiveRecord::RecordNotFound] when an id is not one of the rule's
  def assign(attributes)
    attributes = attributes.to_h.deep_symbolize_keys
    conditions = attributes.delete(:conditions)
    actions = attributes.delete(:actions)
    @conditions_replaced = !conditions.nil?

    rule.assign_attributes(attributes)
    rule.assign_attributes(conditions_attributes: condition_changes(conditions)) if conditions
    assign_actions(actions) if actions
  end

  # What is wrong with the rule is in its errors.
  def save
    return false unless rule.valid?

    check_conditions
    check_actions
    rule.errors.empty? && rule.save_joining_group
  end

  # The rule as assigned, only to look up what it would match. Nil with errors on
  # the rule when its conditions are not valid.
  def unsaved_copy
    rule.errors.clear
    live(rule.conditions).each do |condition|
      condition.errors.full_messages.each { |message| rule.errors.add(:base, message) } unless condition.valid?
    end
    check_conditions if rule.errors.empty?
    return if rule.errors.any?

    Rule.new(family: rule.family, resource_type: rule.resource_type, effective_date: rule.effective_date).tap do |copy|
      copy_conditions(live(rule.conditions), copy.conditions)
    end
  end

  private
    attr_reader :rule

    def condition_changes(entries)
      replacing(rule.conditions, entries) do |entry, condition|
        next entry unless entry.key?(:sub_conditions)

        sub_conditions = condition ? condition.sub_conditions : []
        entry.except(:sub_conditions).merge(
          sub_conditions_attributes: replacing(sub_conditions, entry[:sub_conditions])
        )
      end
    end

    # An email action sent without the id of the current one keeps the baseline
    # that one recorded (see Rule::Action#keep_notification_baseline).
    def assign_actions(entries)
      had_email_action = rule.stored_email_notification_action?
      rule.assign_attributes(actions_attributes: replacing(rule.actions, entries))
      rule.actions.select(&:new_record?).each { |action| action.keep_notification_baseline = had_email_action }
    end

    # Nested attributes that change, add and remove until only the entries are left.
    def replacing(records, entries)
      records_by_id = records.index_by(&:id)
      kept_ids = entries.filter_map { |entry| entry[:id] }
      changes = entries.map do |entry|
        block_given? ? yield(entry, records_by_id[entry[:id]]) : entry
      end

      changes + (records_by_id.keys - kept_ids).map { |id| { id: id, _destroy: true } }
    end

    def live(records)
      records.reject(&:marked_for_destruction?)
    end

    def touched?(record)
      record.new_record? || record.changed?
    end

    def check_conditions
      live(rule.conditions).each do |condition|
        condition.compound? ? check_compound(condition) : check_condition(condition)
      end
    end

    # Without sub-conditions a group would match every transaction.
    def check_compound(condition)
      sub_conditions = live(condition.sub_conditions)
      was_emptied = sub_conditions.empty? && (touched?(condition) || condition.sub_conditions.any?)

      if was_emptied
        rule.errors.add(:base, "#{condition.class.human_attribute_name(:sub_conditions)} #{I18n.t("errors.messages.blank")}")
      elsif touched?(condition) && COMPOUND_OPERATORS.exclude?(condition.operator)
        report(condition, condition.condition_type.humanize, :operator)
      end

      sub_conditions.each { |sub_condition| check_condition(sub_condition) }
    end

    def check_condition(condition)
      return unless touched?(condition)

      filter = condition.filter
      return report(condition, filter.label, :operator) unless condition.operators.map(&:last).include?(condition.operator)
      return if Rule::ConditionFilter::VALUELESS_OPERATORS.include?(condition.operator)

      report(condition, filter.label, :value) unless condition_value_offered?(filter, condition)
    end

    def condition_value_offered?(filter, condition)
      case filter.type
      when "number" then number?(condition.value)
      when "select" then offered?(condition.options, condition.value)
      else true
      end
    end

    def check_actions
      live(rule.actions).select { |action| touched?(action) }.each do |action|
        executor = action.executor
        # An action type may be saved but no longer offered, such as an AI action
        # whose provider is gone.
        is_offered = !action.action_type_changed? || offered_action_types.include?(action.action_type)
        next report(action, executor.label, :action_type) unless is_offered

        report(action, executor.label, :value) unless action_value_offered?(executor, action.value)
      end

      check_untouched_split if @conditions_replaced
    end

    # Fixed shares have to match the amount in the conditions.
    def check_untouched_split
      split = live(rule.actions).find { |action| action.action_type == "split_transaction" && !touched?(action) }
      return if split.nil? || split.valid?

      rule.errors.add(:base, "#{split.executor.label}: #{split.errors.full_messages.to_sentence}")
    end

    def offered_action_types
      @offered_action_types ||= Rule.new(family: rule.family, resource_type: rule.resource_type).action_executors.map(&:key)
    end

    # The value of a split is checked by Rule::Action.
    def action_value_offered?(executor, value)
      case executor.type
      when "select" then offered?(executor.options, value)
      when "multi_select" then value.present? && value.split(",").all? { |id| offered?(executor.options, id) }
      when "text" then value.present?
      else true
      end
    end

    def offered?(options, value)
      options.any? { |_label, id| id.to_s == value.to_s }
    end

    def number?(value)
      BigDecimal(value.to_s, exception: false)&.finite? || false
    end

    def report(record, label, attribute)
      record.errors.add(attribute, :invalid)
      rule.errors.add(:base, "#{label}: #{record.errors.full_messages_for(attribute).to_sentence}")
    end

    def copy_conditions(conditions, target)
      conditions.each do |condition|
        copy = target.build(condition.slice(:condition_type, :operator, :value))
        copy_conditions(live(condition.sub_conditions), copy.sub_conditions) if condition.compound?
      end
    end
end
