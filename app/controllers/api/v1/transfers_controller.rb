# frozen_string_literal: true

class Api::V1::TransfersController < Api::V1::BaseController
  include Pagy::Backend
  include Api::V1::TransferDecisionFiltering

  REVIEW_STATUSES = %w[confirmed rejected].freeze

  before_action :ensure_read_scope, only: [ :index, :show ]
  before_action :ensure_write_scope, only: :update
  before_action :set_transfer, only: [ :show, :update ]
  before_action :ensure_write_permission, only: :update

  def index
    transfers_query = apply_transfer_decision_filters(transfers_scope, status_model: Transfer).order(created_at: :desc)
    @per_page = safe_per_page_param

    @pagy, @transfers = pagy(
      transfers_query,
      page: safe_page_param,
      limit: @per_page
    )

    render :index
  rescue Api::V1::TransferDecisionFiltering::InvalidFilterError => e
    render_validation_error(e.message)
  end

  def show
    render :show
  end

  # PATCH /api/v1/transfers/:id
  #
  # Confirms or rejects a pending auto-match, as the web does. A rejected pair
  # is unlinked and never suggested again.
  def update
    status = params.dig(:transfer, :status)
    unless REVIEW_STATUSES.include?(status)
      return render_validation_error("status must be one of: #{REVIEW_STATUSES.join(", ")}")
    end

    # Locked and rechecked, so of two concurrent reviews only the first acts
    reviewed = @transfer.with_lock do
      next false unless @transfer.pending?

      status == "confirmed" ? @transfer.confirm! : @transfer.reject!
      true
    end
    return render_validation_error("Only a pending transfer can be confirmed or rejected") unless reviewed

    return head :no_content if status == "rejected"

    # confirm! gave both legs their transfer kinds
    @transfer.reload
    render :show
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    # Either answer rewrites both legs
    def ensure_write_permission
      require_api_account_permission!(@transfer.outflow_transaction.entry.account) &&
        require_api_account_permission!(@transfer.inflow_transaction.entry.account)
    end

    def set_transfer
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      @transfer = transfers_scope.find(params[:id])
    end

    def transfers_scope
      transfer_decision_scope(Transfer)
    end
end
