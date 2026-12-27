# frozen_string_literal: true

# Reads a rule as clients send it. Malformed parts are refused: dropped silently,
# a missing condition would let the rule match every transaction.
module Api::V1::RuleDefinitionParams
  extend ActiveSupport::Concern

  MalformedError = Class.new(StandardError)

  FLAGS = %i[active stop_processing apply_immediately].freeze
  CONDITION_FIELDS = %i[id condition_type operator value].freeze
  SPLIT_ROW_FIELDS = [ :type, :name, :share, :category_id, :merchant_id, tag_ids: [] ].freeze

  included do
    wrap_parameters false

    rescue_from MalformedError do |error|
      render_unprocessable(error.message)
    end
  end

  private

    def assign_definition(editor, definition)
      refusing_unknown_parts { editor.assign(definition) }
    end

    def refusing_unknown_parts
      yield
    rescue ActiveRecord::RecordNotFound
      raise MalformedError, "Conditions or actions include one the rule does not have"
    end

    def definition_version
      version = params[:rule][:definition_version]
      replaces_definition = %i[conditions actions].any? { |list| params[:rule].key?(list) }
      raise MalformedError, "definition_version is needed to change conditions or actions" if replaces_definition && version.blank?

      version
    end

    def rule_definition
      sent = params.require(:rule)
      raise MalformedError, "rule must be an object" unless sent.is_a?(ActionController::Parameters)

      check_dropped_nulls(sent)
      check_lists(sent)
      check_effective_date(sent[:effective_date])

      sent.permit(
        :name, :effective_date, *FLAGS, :rule_group_id, :new_rule_group_name,
        conditions: [ *CONDITION_FIELDS, sub_conditions: CONDITION_FIELDS ],
        actions: [ :id, :action_type, :value, { value: [] }, split_rows: SPLIT_ROW_FIELDS ]
      ).reject { |field, value| field.to_sym.in?(FLAGS) && value.to_s.empty? }
    end

    # Rails drops nulls from lists, which would turn [null] into the empty list
    # that removes every condition. So what was sent is read again, and only JSON
    # can tell that a list is empty.
    def check_dropped_nulls(sent)
      body = request.content_mime_type&.json? ? ActiveSupport::JSON.decode(request.raw_post) : nil
      sent_rule = body.is_a?(Hash) && body["rule"].is_a?(Hash) ? body["rule"] : {}
      was_emptied = %i[conditions actions].any? { |list| sent[list] == [] && sent_rule[list.to_s] != [] }

      raise MalformedError, "Lists must not contain null" if was_emptied || null_in_list?(sent_rule)
    end

    def null_in_list?(json)
      case json
      when Array then json.any? { |entry| entry.nil? || null_in_list?(entry) }
      when Hash then json.each_value.any? { |entry| null_in_list?(entry) }
      else false
      end
    end

    def check_lists(sent)
      conditions = checked_list(sent, :conditions)
      conditions.each { |condition| checked_list(condition, :sub_conditions) }
      checked_list(sent, :actions).each { |action| checked_list(action, :split_rows) }
    end

    def checked_list(parent, key)
      return [] unless parent.key?(key)

      list = parent[key]
      return list if list.is_a?(Array) && list.all?(ActionController::Parameters)

      raise MalformedError, "#{key} must be an array of objects"
    end

    def check_effective_date(date)
      return if date.blank? || parse_date(date)

      raise MalformedError, "effective_date must be a YYYY-MM-DD date"
    end
end
