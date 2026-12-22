# frozen_string_literal: true

# Resolves a pending transaction that the bank has booked as a second one, as
# the web's "Possible duplicate" notice and its pending duplicate merger do.
class Api::V1::PendingDuplicatesController < Api::V1::BaseController
  include Pagy::Backend
  include Api::V1::TransactionLookup

  class MergeRefusedError < StandardError
    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end
  end
  private_constant :MergeRefusedError

  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, only: [ :create, :destroy ]
  before_action :set_transaction
  before_action :ensure_merge_permission, only: :create
  before_action :ensure_dismiss_permission, only: :destroy

  # GET /api/v1/transactions/:transaction_id/pending_duplicate
  def show
    @suggested_entry = suggested_entry
    @can_merge = @transaction.pending? && account_policy.permits?(:annotate)
    @can_dismiss = account_policy.permits?(:write)

    # The id settles ties, so that no candidate moves between two pages
    candidates = @transaction.pending_duplicate_candidates(limit: nil, offset: nil).order(:id)
    @per_page = safe_per_page_param
    @pagy, @candidate_entries = pagy(
      candidates.includes(:account, :entryable),
      page: safe_page_param,
      limit: @per_page
    )

    render :show
  end

  # POST /api/v1/transactions/:transaction_id/pending_duplicate
  #
  # Deletes the pending transaction and answers with the posted one.
  def create
    posted_transaction_id = posted_transaction_id_param
    return render_validation_error(t("pending_duplicate_merges.create.no_posted_selected")) if posted_transaction_id.blank?

    pending_date = @entry.date
    posted_entry = merge_into!(posted_transaction_id).reload
    posted_entry.account.sync_later(window_start_date: [ pending_date, posted_entry.date ].min)

    @transaction = posted_entry.transaction
    render "api/v1/transactions/show"
  rescue MergeRefusedError => e
    render_refused(e.code, e.message)
  rescue ActiveRecord::RecordNotFound
    render_gone
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed,
         ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout => e
    Rails.logger.error("Failed to merge pending transaction #{params[:transaction_id]}: #{e.message}")
    render_refused("merge_failed", t("pending_duplicate_merges.create.merge_failed"))
  end

  # DELETE /api/v1/transactions/:transaction_id/pending_duplicate
  #
  # Keeps both transactions. The suggestion does not come back.
  def destroy
    dismissed = ActiveRecord::Base.transaction do
      lock_transaction!
      @transaction.dismiss_duplicate_suggestion!
    end
    return render_refused("no_suggestion", t("transactions.dismiss_duplicate.failure")) unless dismissed

    render "api/v1/transactions/show"
  rescue ActiveRecord::RecordNotFound
    render_gone
  rescue ActiveRecord::RecordInvalid, ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout => e
    Rails.logger.error("Failed to dismiss duplicate suggestion for transaction #{params[:transaction_id]}: #{e.message}")
    render_refused("dismiss_failed", t("transactions.dismiss_duplicate.failure"))
  end

  private

    def ensure_read_scope
      authorize_scope!(:read)
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_transaction
      load_accessible_transaction(params[:transaction_id])
    end

    # Both transactions are in the same account, so this covers the posted one.
    def ensure_merge_permission
      require_api_account_permission!(@entry.account, :annotate)
    end

    def ensure_dismiss_permission
      require_api_account_permission!(@entry.account, :write)
    end

    def account_policy
      @account_policy ||= AccountPolicy.new(current_resource_owner, @entry.account)
    end

    def suggested_entry
      return unless @transaction.pending?

      suggested = @transaction.potential_duplicate_entry
      @transaction.mergeable_posted_entries.find_by(id: suggested.id) if suggested
    end

    # A sync can book the pending transaction itself until it is locked. The
    # entry goes first, as in Transaction#merge_with_duplicate!.
    #
    # @raise [ActiveRecord::RecordNotFound] when another request merged or
    #   deleted it meanwhile
    def lock_transaction!
      @entry.lock!
      @transaction.reload
    end

    # A refused merge must leave no trace, not even the stored pick.
    def merge_into!(posted_transaction_id)
      ActiveRecord::Base.transaction do
        lock_transaction!
        unless @transaction.pending?
          raise MergeRefusedError.new("not_pending", t("pending_duplicate_merges.set_transaction.pending_only"))
        end

        posted_entry = @transaction.mergeable_posted_entries.find_by(entryable_id: posted_transaction_id)
        unless posted_entry
          raise MergeRefusedError.new("invalid_posted_transaction", t("pending_duplicate_merges.create.invalid_transaction"))
        end

        unless Transaction::PendingDuplicateMerger.new(@transaction).merge_with(posted_entry)
          raise MergeRefusedError.new("merge_failed", t("pending_duplicate_merges.create.merge_failed"))
        end

        posted_entry
      end
    end

    def posted_transaction_id_param
      choice = params.permit(pending_duplicate: [ :posted_transaction_id ])[:pending_duplicate]
      choice[:posted_transaction_id] if choice.is_a?(ActionController::Parameters)
    end

    def render_gone
      render_json({ error: "not_found", message: "Transaction not found" }, status: :not_found)
    end

    def render_refused(code, message)
      render_json({ error: code, message: message, errors: [ message ] }, status: :unprocessable_entity)
    end
end
