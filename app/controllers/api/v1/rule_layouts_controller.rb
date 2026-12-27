# frozen_string_literal: true

# All rules with their groups, in the order they run in.
class Api::V1::RuleLayoutsController < Api::V1::BaseController
  include Api::V1::RuleEditing

  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, only: :update
  before_action :reject_guest_writes!, only: :update

  # GET /api/v1/rule_layout
  def show
    load_layout
  end

  # PATCH /api/v1/rule_layout
  def update
    Rule::Layout.new(family).reorder!(params.require(:items))
    load_layout
    render :show
  rescue ArgumentError
    render_layout_changed
  end

  private

    def load_layout
      rules = family.rules.includes(:actions, conditions: :sub_conditions).ordered.to_a
      Rule.share_option_lists(rules)
      @items = Rule::Layout.new(family, rules: rules).items
      @can_edit = !current_resource_owner.guest?
    end
end
