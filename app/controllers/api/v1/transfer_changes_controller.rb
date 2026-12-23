# frozen_string_literal: true

# Removes transfers, as the web's transfer drawer does.
class Api::V1::TransferChangesController < Api::V1::BaseController
  include Api::V1::TransferLookup

  before_action :ensure_write_scope
  before_action :set_transfer, only: :destroy

  # DELETE /api/v1/transfers/:id
  #
  # Keeps both transactions, which count on their own again, and deletes the
  # transfer's fees. Answers with what is left of the transfer.
  def destroy
    unlinker = Transfer::Unlinker.new(@transfer, user: current_resource_owner)
    return unless require_api_account_permission!(unlinker.permission_account, resource: "transfer")

    entries = readable_entries_of(@transfer)
    fee_ids = @transfer.fee_transaction_ids
    unlinker.unlink!

    @removed_transaction_ids = fee_ids
    @transactions = Transaction.where(id: entries.map(&:entryable_id) - fee_ids).to_a
    render :destroy
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed => e
    Rails.logger.error("Failed to remove transfer #{params[:id]}: #{e.message}")
    render_validation_error("The transfer could not be removed")
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_transfer
      load_accessible_transfer(params[:id])
    end
end
