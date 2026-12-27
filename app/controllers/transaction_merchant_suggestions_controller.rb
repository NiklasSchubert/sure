class TransactionMerchantSuggestionsController < ApplicationController
  before_action :require_non_guest!

  def show
    @entry = Current.accessible_entries.transactions.find(params[:transaction_id])
    @suggestion = Merchant::Suggestions.new(Current.family, user: Current.user).for_merchant(@entry.transaction.merchant)
  end
end
