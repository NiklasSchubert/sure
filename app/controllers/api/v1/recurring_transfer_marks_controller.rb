# frozen_string_literal: true

# Marks a transfer as recurring, as the web's transfer drawer does.
class Api::V1::RecurringTransferMarksController < Api::V1::BaseController
  include Api::V1::TransferLookup

  before_action -> { authorize_scope!(:write) }
  before_action :set_transfer
  before_action :ensure_recurring_enabled
  before_action :ensure_write_permission

  # POST /api/v1/transfers/:id/mark_as_recurring
  def create
    recurring_transaction = RecurringTransaction::TransferMarker.new(@transfer).mark!

    render partial: "api/v1/recurring_transactions/recurring_transaction",
           locals: { recurring_transaction: recurring_transaction },
           formats: :json,
           status: :created
  rescue RecurringTransaction::TransferMarker::AlreadyRecurringError
    render_json({ error: "conflict", message: t("recurring_transactions.transfer_already_exists") }, status: :conflict)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    render_validation_error(t("recurring_transactions.transfer_creation_failed"))
  end

  private

    def set_transfer
      load_accessible_transfer(params[:id])
    end

    def ensure_recurring_enabled
      return unless family.recurring_transactions_disabled?

      render_json({ error: "recurring_disabled", message: t("recurring_transactions.transfer_feature_disabled") }, status: :forbidden)
    end

    def ensure_write_permission
      [ @transfer.from_account, @transfer.to_account ].all? do |account|
        require_api_account_permission!(account)
      end
    end
end
