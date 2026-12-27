# frozen_string_literal: true

# What a merchant alias means for the transactions that are already there: preview,
# apply and undo, as on the web's page for it.
class Api::V1::MerchantAliasTransactionsController < Api::V1::BaseController
  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, except: :show
  before_action :reject_guest_writes!
  before_action :set_existing_transactions

  # GET /api/v1/merchant_aliases/:merchant_alias_id/existing_transactions
  def show
    render :show
  end

  # POST /api/v1/merchant_aliases/:merchant_alias_id/existing_transactions
  def create
    render_json({ changed_count: @existing_transactions.apply! })
  end

  # DELETE /api/v1/merchant_aliases/:merchant_alias_id/existing_transactions
  def destroy
    render_json({ changed_count: @existing_transactions.undo! })
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_existing_transactions
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:merchant_alias_id])

      user = current_resource_owner
      merchant_alias = user.family.merchant_aliases.visible_to(user).find(params[:merchant_alias_id])
      @existing_transactions = merchant_alias.existing_transactions(user)
    rescue ActiveRecord::RecordNotFound
      render_json({ error: "not_found", message: "Merchant rule not found" }, status: :not_found)
    end
end
