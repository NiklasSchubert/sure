# frozen_string_literal: true

# The folders of the rule list. GET /api/v1/rule_layout lists them.
class Api::V1::RuleGroupsController < Api::V1::BaseController
  include Api::V1::RuleEditing

  before_action :ensure_write_scope
  before_action :reject_guest_writes!
  before_action :set_rule_group, except: :create

  # POST /api/v1/rule_groups
  def create
    @rule_group = family.rule_groups.new
    save_name(status: :created)
  end

  # PATCH /api/v1/rule_groups/:id
  def update
    save_name(status: :ok)
  end

  # DELETE /api/v1/rule_groups/:id
  #
  # The rules stay where they are, without a group.
  def destroy
    @rule_group.destroy!
    head :no_content
  end

  # PATCH /api/v1/rule_groups/:id/reorder
  def reorder
    Rule::Layout.new(family).reorder_group!(@rule_group, params.require(:rule_ids))
    head :no_content
  rescue ArgumentError
    render_layout_changed
  end

  # PATCH /api/v1/rule_groups/:id/activation
  def activation
    active = ActiveModel::Type::Boolean.new.cast(params[:active])
    return render_unprocessable("active must be true or false") if active.nil?

    unchanged = @rule_group.switch_rules(active)
    render_json({ unchanged_rule_ids: unchanged.map(&:id) })
  end

  private

    def set_rule_group
      raise ActiveRecord::RecordNotFound, "Rule group not found" unless valid_uuid?(params[:id])

      @rule_group = family.rule_groups.find(params[:id])
    end

    def save_name(status:)
      if @rule_group.update(params.expect(rule_group: [ :name ]))
        render_json({ id: @rule_group.id, name: @rule_group.name }, status: status)
      else
        render_unprocessable(*@rule_group.errors.full_messages)
      end
    rescue ActiveRecord::RecordNotUnique
      @rule_group.errors.add(:name, :taken)
      render_unprocessable(*@rule_group.errors.full_messages)
    end
end
