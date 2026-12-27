class AutoMatchesController < ApplicationController
  layout "settings"

  # The toggle is family-wide and turning it off destroys every pending
  # suggestion, including ones between other members' private accounts.
  before_action :require_admin!, only: :update_settings

  def index
    @family = Current.family
    @pending_review = Transfer::PendingReview.new(Current.user)
    scope = @pending_review.transfers
      .includes(inflow_transaction: [ { entry: :account }, :merchant ], outflow_transaction: [ { entry: :account }, :merchant ])
      .order(created_at: :desc)
    @pagy, @pending_transfers = pagy(scope, limit: safe_per_page)
  end

  def update_settings
    Current.family.switch_auto_match_transfers!(enabled: params[:auto_match_transfers_disabled] != "true")

    respond_to do |format|
      format.html do
        flash[:notice] = t(".settings_updated")
        redirect_to auto_matches_path
      end
    end
  end

  def bulk_update
    status = bulk_update_params[:status]
    transfer_ids = Array(bulk_update_params[:transfer_ids]).reject(&:blank?)

    unless Transfer::PendingReview::ANSWERS.include?(status) && transfer_ids.present?
      redirect_to auto_matches_path, alert: t(".invalid_selection")
      return
    end

    updated_count = Transfer::PendingReview.new(Current.user).answer!(transfer_ids, status)

    notice = status == "confirmed" ? t(".bulk_confirmed", count: updated_count) : t(".bulk_rejected", count: updated_count)
    redirect_to auto_matches_path, notice: notice
  end

  private
    def bulk_update_params
      params.permit(:status, transfer_ids: [])
    end
end
