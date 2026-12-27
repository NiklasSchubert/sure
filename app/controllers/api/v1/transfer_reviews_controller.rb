# frozen_string_literal: true

# The web's "Auto matches" page: the automatic matches waiting for an answer,
# and the household's switch for matching.
class Api::V1::TransferReviewsController < Api::V1::BaseController
  include Pagy::Backend

  before_action :ensure_read_scope, only: :show
  before_action -> { authorize_scope!(:write) }, only: %i[create update]
  before_action :ensure_admin, only: :update

  helper_method :pending_review

  # GET /api/v1/transfer_review
  def show
    transfers = pending_review.transfers
      .includes(inflow_transaction: { entry: :account }, outflow_transaction: { entry: :account })
      .order(created_at: :desc, id: :asc)
    @per_page = safe_per_page_param
    @pagy, @transfers = pagy(transfers, page: safe_page_param, limit: @per_page)
    @enabled = !family.auto_match_transfers_disabled?
    @can_switch = current_resource_owner.admin?
  end

  # POST /api/v1/transfer_review
  #
  # Leaves out what the user may not answer or someone answered meanwhile. A
  # rejected pair is never suggested again.
  def create
    status = params[:status]
    unless Transfer::PendingReview::ANSWERS.include?(status)
      return render_validation_error("status must be one of: #{Transfer::PendingReview::ANSWERS.join(", ")}")
    end

    transfer_ids = params[:transfer_ids]
    unless transfer_ids.is_a?(Array) && transfer_ids.any? && transfer_ids.all? { |id| valid_uuid?(id) }
      return render_validation_error("transfer_ids must be an array of transfer ids")
    end

    render_json({ answered_count: pending_review.answer!(transfer_ids, status) })
  end

  # PATCH /api/v1/transfer_review
  #
  # Switching matching off removes the matches still waiting for an answer.
  def update
    enabled = params[:enabled]
    return render_validation_error("enabled must be true or false") unless [ true, false ].include?(enabled)

    family.switch_auto_match_transfers!(enabled: enabled)
    render_json({ enabled: enabled })
  end

  private

    def family
      current_resource_owner.family
    end

    def pending_review
      @pending_review ||= Transfer::PendingReview.new(current_resource_owner)
    end

    def ensure_admin
      return if current_resource_owner.admin?

      render_json({ error: "forbidden", message: t("shared.require_admin") }, status: :forbidden)
    end
end
