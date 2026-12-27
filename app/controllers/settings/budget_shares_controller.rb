class Settings::BudgetSharesController < ApplicationController
  layout "settings"

  def update
    eligible_members = Current.user.budget_share_candidates

    BudgetShare.transaction do
      sharing_members_params.each do |member_params|
        viewer = eligible_members.find_by(id: member_params[:viewer_id])
        next unless viewer

        Current.user.share_budget_with(viewer, permission: member_params[:permission])
      end
    end

    redirect_to settings_preferences_path, notice: t(".success")
  end

  private
    def sharing_members_params
      return [] unless params.dig(:budget_shares, :members)

      members = params.require(:budget_shares).permit(
        members: [ :viewer_id, :permission ]
      )[:members]

      members.is_a?(Array) ? members : members&.values || []
    end
end
