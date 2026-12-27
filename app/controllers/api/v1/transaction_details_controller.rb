# frozen_string_literal: true

# What the web's transaction drawer shows beyond the transaction itself: its
# protection from bank syncs, and the investment activity.
class Api::V1::TransactionDetailsController < Api::V1::BaseController
  include Api::V1::TransactionLookup

  before_action :ensure_read_scope, only: :show
  before_action -> { authorize_scope!(:write) }, except: :show
  before_action :set_transaction
  before_action :ensure_account_write_permission, except: :show

  helper_method :can_update?, :takes_activity_label?

  # GET /api/v1/transactions/:transaction_id/details
  def show
  end

  # PATCH /api/v1/transactions/:transaction_id/details
  def update
    return render_validation_error("investment_activity_label is required") unless params.key?(:investment_activity_label)
    return render_validation_error("Only a transaction in an investment or crypto account has an activity") unless takes_activity_label?

    label = params[:investment_activity_label].presence
    unless label.nil? || Transaction::ACTIVITY_LABELS.include?(label)
      return render_validation_error("investment_activity_label must be one of: #{Transaction::ACTIVITY_LABELS.join(", ")}")
    end

    save_activity_label(label)
    render :show
  end

  # POST /api/v1/transactions/:transaction_id/details/unlock
  def unlock
    @entry.unlock_for_sync!
    render :show
  end

  private

    def set_transaction
      load_accessible_transaction(params[:transaction_id])
    end

    def ensure_account_write_permission
      require_api_account_permission!(@entry.account, :write)
    end

    def can_update?
      AccountPolicy.new(current_resource_owner, @entry.account).permits?(:write)
    end

    def takes_activity_label?
      @entry.account.investment? || @entry.account.crypto?
    end

    # In the steps of the web's TransactionsController#update
    def save_activity_label(label)
      rule_input = @entry.rule_input_snapshot
      @entry.update!(entryable_attributes: { id: @entry.entryable_id, investment_activity_label: label })
      return unless @entry.saved_changes_affect_balances?

      @entry.lock_saved_attributes!
      @entry.mark_user_modified!
      @entry.transaction.lock_attr!(:tag_ids) if @entry.transaction.tags.any?
      @entry.sync_account_later
      @entry.apply_immediate_rules_later(changed_from: rule_input)
    end
end
