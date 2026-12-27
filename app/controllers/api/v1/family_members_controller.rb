# frozen_string_literal: true

class Api::V1::FamilyMembersController < Api::V1::BaseController
  include Api::V1::SettingChanges, Api::V1::MobileAppOnly, Api::V1::HouseholdAccess

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, only: :destroy
  before_action :ensure_mobile_app
  before_action :ensure_household_shown, only: :index
  before_action :ensure_household_admin, only: :destroy

  # GET /api/v1/family_members
  def index
    members = family.users.order(:created_at)
    render_json({ family_members: members.map { |member| member_json(member) } })
  end

  # DELETE /api/v1/family_members/:id
  def destroy
    raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

    outcome = family.remove_member(family.users.find(params[:id]), by: current_resource_owner)
    return head :no_content if outcome == :member_removed

    render_json({ error: outcome, message: t("settings.profiles.destroy.#{outcome}") }, status: :unprocessable_entity)
  end

  private

    def member_json(member)
      {
        id: member.id,
        name: member.display_name,
        role: member.role,
        removable: current_resource_owner.admin? && member != current_resource_owner
      }
    end
end
