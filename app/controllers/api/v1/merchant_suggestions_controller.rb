# frozen_string_literal: true

# Merchants that are probably the same, and the user's answers.
class Api::V1::MerchantSuggestionsController < Api::V1::BaseController
  MAX_LISTED = 50

  wrap_parameters false

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, except: :index
  before_action :reject_guest_writes!, except: :index
  before_action :set_merchants, except: :index

  # GET /api/v1/merchant_suggestions
  def index
    @can_change = !current_resource_owner.guest?
    @total_count = suggestions.size
    @merchant_suggestions = suggestions.first(MAX_LISTED)
    ActiveRecord::Associations::Preloader.new(
      records: @merchant_suggestions.flat_map { |suggestion| [ suggestion.merchant, suggestion.target ] },
      associations: [ :website_logo, { logo_attachment: :blob } ]
    ).call
    render :index
  end

  # POST /api/v1/merchant_suggestions/merge
  def merge
    @target = params.key?(:target_id) ? find_merchant(params[:target_id]) : @suggested
    return render_not_found if @target.nil? || @target == @merchant

    suggestions.merge!(@merchant, @target, instead_of: @suggested)
    render :merge
  rescue Merchant::Merger::RecurringSeriesConflictError => e
    render_json({ error: "recurring_series_conflict", message: e.message, errors: [ e.message ] }, status: :unprocessable_entity)
  rescue ActiveRecord::RecordNotFound, ActiveRecord::InvalidForeignKey, Merchant::Merger::UnauthorizedMerchantError
    # Another request deleted one of them meanwhile
    render_not_found
  end

  # POST /api/v1/merchant_suggestions/reject
  def reject
    suggestions.reject!(@merchant, @suggested)
    head :no_content
  end

  private

    def suggestions
      @suggestions ||= Merchant::Suggestions.new(current_resource_owner.family, user: current_resource_owner)
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_merchants
      @merchant = find_merchant(params[:merchant_id])
      @suggested = find_merchant(params[:suggested_id])
      render_not_found if @merchant.nil? || @suggested.nil?
    end

    def find_merchant(id)
      suggestions.answerable_merchants.find_by(id: id) if valid_uuid?(id)
    end

    def render_not_found
      render_json({ error: "not_found", message: "Merchant not found" }, status: :not_found)
    end
end
