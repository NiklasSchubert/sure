# frozen_string_literal: true

class Api::V1::ValuationDeletionsController < Api::V1::BaseController
  before_action :ensure_write_scope
  before_action :set_entry
  before_action :ensure_write_permission

  # DELETE /api/v1/valuations/:id
  def destroy
    @entry.destroy!
    @entry.sync_account_later

    render_json({ message: "Valuation deleted successfully" })
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_entry
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      family = current_resource_owner.family
      @entry = family.entries.valuations
        .where(account_id: family.accounts.accessible_by(current_resource_owner).select(:id))
        .find(params[:id])
    rescue ActiveRecord::RecordNotFound
      render_json({ error: "not_found", message: "Valuation not found" }, status: :not_found)
    end

    def ensure_write_permission
      require_api_account_permission!(@entry.account, resource: "valuation")
    end
end
