class MerchantAlias::ExistingTransactionsController < ApplicationController
  before_action :require_non_guest!
  before_action :set_existing_transactions

  def show
    @breadcrumbs = [
      [ t("breadcrumbs.home"), root_path ],
      [ t("breadcrumbs.merchants"), family_merchants_path ],
      [ @merchant_alias.description, nil ]
    ]
    @matching_count = @existing_transactions.matching.count
    @matched_count = @existing_transactions.matched.count
    @preview = @existing_transactions.preview

    render layout: "settings"
  end

  def create
    redirect_to family_merchants_path, notice: t(".success", count: @existing_transactions.apply!)
  end

  def destroy
    redirect_to family_merchants_path, notice: t(".success", count: @existing_transactions.undo!)
  end

  private
    def set_existing_transactions
      @merchant_alias = Current.family.merchant_aliases.visible_to(Current.user).find(params[:merchant_alias_id])
      @existing_transactions = @merchant_alias.existing_transactions(Current.user)
    end
end
