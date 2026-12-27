# frozen_string_literal: true

# What the web's rule form offers: the condition and action types with their
# operators and choices.
class Api::V1::RuleOptionsController < Api::V1::BaseController
  include Api::V1::RuleEditing

  before_action :ensure_read_scope
  before_action :reject_guest_writes!

  # GET /api/v1/rule_options
  def show
    @rule = family.rules.new(resource_type: "transaction")
    @split_executor = @rule.registry.get_executor!("split_transaction")
    @rule_groups = family.rule_groups.alphabetically
  end
end
