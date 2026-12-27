class TransactionMerchantMatchesController < ApplicationController
  def destroy
    entry = Current.accessible_entries.transactions.find(params[:transaction_id])
    return unless require_account_permission!(entry.account, :annotate, redirect_path: transaction_path(entry))

    if entry.transaction.merchant_match&.undo!
      redirect_back_or_to transactions_path, notice: t(".success")
    else
      redirect_back_or_to transactions_path, alert: t(".nothing_to_undo")
    end
  end
end
