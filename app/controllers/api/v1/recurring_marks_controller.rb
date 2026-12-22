# frozen_string_literal: true

# Marks a transaction as recurring, as the web's "Mark as recurring" button does.
class Api::V1::RecurringMarksController < Api::V1::BaseController
  include Api::V1::TransactionLookup

  before_action :ensure_write_scope
  before_action :set_transaction
  before_action :ensure_account_write_permission

  # POST /api/v1/transactions/:id/mark_as_recurring
  def create
    recurring_transaction = RecurringTransaction::Marker.new(@transaction, user: current_resource_owner).mark!

    render partial: "api/v1/recurring_transactions/recurring_transaction",
           locals: { recurring_transaction: recurring_transaction },
           formats: :json,
           status: :created
  rescue RecurringTransaction::Marker::AlreadyRecurringError => e
    render_conflict(e.message)
  rescue ActiveRecord::RecordNotUnique
    render_conflict(t("recurring_transactions.already_exists"))
  rescue ActiveRecord::RecordInvalid => e
    render_json({
      error: "validation_failed",
      message: t("recurring_transactions.creation_failed"),
      errors: e.record.errors.full_messages
    }, status: :unprocessable_entity)
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_transaction
      load_accessible_transaction(params[:id])
    end

    def ensure_account_write_permission
      require_api_account_permission!(@entry.account, :write, resource: "transaction")
    end

    def render_conflict(message)
      render_json({ error: "conflict", message: message }, status: :conflict)
    end
end
