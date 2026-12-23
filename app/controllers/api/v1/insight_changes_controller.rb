# frozen_string_literal: true

# Undoes an acknowledgement and asks for fresh insights, by the web's rules.
class Api::V1::InsightChangesController < Api::V1::BaseController
  before_action :ensure_write_scope
  before_action :reject_guest_writes!
  before_action :require_preview_features_for_api

  # PATCH /api/v1/insights/:id/unacknowledge
  def unacknowledge
    raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

    insight = shared_insights.find(params[:id])
    insight.with_lock do
      # Account access can change while this request waits for the row lock.
      raise ActiveRecord::RecordNotFound unless shared_insights.exists?(id: insight.id)

      insight.unacknowledge!
    end
    head :no_content
  end

  # POST /api/v1/insights/refresh
  def refresh
    # The job itself skips a family whose insights are already being generated.
    GenerateInsightsJob.perform_later(family_id: current_resource_owner.family_id)

    render_json({ message: t("insights.refresh.queued") }, status: :accepted)
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def require_preview_features_for_api
      return if current_resource_owner.preview_features_enabled?

      render_json(
        { error: "feature_disabled", message: "Preview features are not enabled for this user" },
        status: :forbidden
      )
    end

    def shared_insights
      current_resource_owner.family.insights.about_shared_accounts
    end
end
