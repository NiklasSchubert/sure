class MerchantAlias::DeletionsController < ApplicationController
  before_action :require_non_guest!

  def new
    @merchant_alias = Current.family.merchant_aliases.visible_to(Current.user).find(params[:merchant_alias_id])
    @matched_count = @merchant_alias.existing_transactions(Current.user).matched.count
  end
end
