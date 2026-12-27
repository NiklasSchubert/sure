class MerchantSuggestionsController < ApplicationController
  MAX_SHOWN = 10

  before_action :require_non_guest!
  before_action :set_merchants, except: :index

  def index
    @suggestions = suggestions
  end

  def choose
    @merchants = suggestions.answerable_merchants.where.not(id: @merchant.id).with_attached_logo.alphabetically
  end

  def merge
    target = params.key?(:target_id) ? find_merchant(:target_id) : @suggested
    return answer_with(alert: t("merchant_suggestions.not_found")) if target.nil? || target == @merchant

    suggestions.merge!(@merchant, target, instead_of: @suggested)
    answer_with(notice: t(".success", merchant: @merchant.name, target: target.name))
  rescue Merchant::Merger::RecurringSeriesConflictError => e
    answer_with(alert: e.message)
  rescue ActiveRecord::RecordNotFound, ActiveRecord::InvalidForeignKey, Merchant::Merger::UnauthorizedMerchantError
    # Another request deleted one of them meanwhile
    answer_with(alert: t("merchant_suggestions.not_found"))
  end

  def reject
    suggestions.reject!(@merchant, @suggested)
    answer_with(notice: t(".success"))
  end

  private
    def suggestions
      @merchant_suggestions ||= Merchant::Suggestions.new(Current.family, user: Current.user)
    end

    def set_merchants
      @merchant = find_merchant(:merchant_id)
      @suggested = find_merchant(:suggested_id)
      answer_with(alert: t("merchant_suggestions.not_found")) if @merchant.nil? || @suggested.nil?
    end

    def find_merchant(param)
      suggestions.answerable_merchants.find_by(id: params[param].to_s)
    end

    def answer_with(**message)
      path = safe_return_to(params[:return_to]) || family_merchants_path
      frame_redirect_to path, **message
    end
end
