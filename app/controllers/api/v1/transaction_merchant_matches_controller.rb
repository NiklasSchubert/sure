# frozen_string_literal: true

# Why a transaction got its merchant automatically, and the way back.
class Api::V1::TransactionMerchantMatchesController < Api::V1::BaseController
  include Api::V1::TransactionLookup

  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, only: :destroy
  before_action :set_transaction
  before_action :ensure_annotate_permission, only: :destroy

  # GET /api/v1/transactions/:transaction_id/merchant_match
  def show
    match = @transaction.merchant_match
    @merchant_match = match if match&.current?
    @can_undo = AccountPolicy.new(current_resource_owner, @entry.account).permits?(:annotate)
    @merchant_suggestion = suggestion_for(@transaction.merchant)
    render :show
  end

  # DELETE /api/v1/transactions/:transaction_id/merchant_match
  def destroy
    return render("api/v1/transactions/show") if @transaction.merchant_match&.undo!

    message = t("transaction_merchant_matches.destroy.nothing_to_undo")
    render_json({ error: "no_match", message: message, errors: [ message ] }, status: :unprocessable_entity)
  end

  private

    def suggestion_for(merchant)
      return if merchant.nil?

      Merchant::Suggestions.new(current_resource_owner.family, user: current_resource_owner).for_merchant(merchant)
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_transaction
      load_accessible_transaction(params[:transaction_id])
    end

    def ensure_annotate_permission
      require_api_account_permission!(@entry.account, :annotate)
    end
end
