class MerchantMatchingsController < ApplicationController
  before_action :require_non_guest!

  def update
    Current.family.switch_auto_merge_merchants!(params[:auto_merge] == "1")
    redirect_to family_merchants_path, notice: t(Current.family.auto_merge_merchants? ? ".on" : ".off")
  end
end
