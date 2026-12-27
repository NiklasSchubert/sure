# frozen_string_literal: true

# Who may see or edit the signed-in user's personal budget. The id is that of
# the other member.
class Api::V1::BudgetSharesController < Api::V1::BaseController
  include Api::V1::SettingChanges

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, only: :update
  before_action :ensure_personal_budgets

  # GET /api/v1/budget_shares
  def index
    permissions = current_resource_owner.budget_shares_given.pluck(:viewer_id, :permission).to_h
    members = current_resource_owner.budget_share_candidates.order(:created_at)
    render_json({ budget_shares: members.map { |member| share_json(member, permissions[member.id]) } })
  end

  # PATCH /api/v1/budget_shares/:id
  def update
    raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

    member = current_resource_owner.budget_share_candidates.find(params[:id])
    require_choice(params, :permission, [ nil, *BudgetShare::PERMISSIONS ])
    return render_validation_error("permission is missing") unless params.key?(:permission)

    current_resource_owner.share_budget_with(member, permission: params[:permission])
    render_json(share_json(member, params[:permission]))
  end

  private

    def ensure_personal_budgets
      return render_preview_features_off unless current_resource_owner.preview_features_enabled?
      return if family.personal_budgets?

      render_forbidden("Personal budgets are switched off", code: "personal_budgets_disabled")
    end

    def share_json(member, permission)
      { id: member.id, name: member.display_name, permission: permission }
    end
end
