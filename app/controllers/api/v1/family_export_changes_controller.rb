# frozen_string_literal: true

# Deletes family exports, and gives up on those whose job was lost.
class Api::V1::FamilyExportChangesController < Api::V1::BaseController
  before_action -> { authorize_scope!(:write) }
  before_action :ensure_admin
  before_action :set_family_export

  # DELETE /api/v1/family_exports/:id
  def destroy
    @family_export.destroy!
    head :no_content
  end

  # POST /api/v1/family_exports/:id/cancel
  def cancel
    return render "api/v1/family_exports/show" if @family_export.force_fail!

    render_json({
      error: "not_cancellable",
      message: "Only an export that has made no progress for #{FamilyExport::PRESUMED_LOST_AFTER.inspect} can be cancelled"
    }, status: :conflict)
  end

  private

    def ensure_admin
      return if current_resource_owner.admin?

      render_json({ error: "forbidden", message: "Family exports require a family admin" }, status: :forbidden)
    end

    def set_family_export
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      @family_export = current_resource_owner.family.family_exports.find(params[:id])
    end
end
