# frozen_string_literal: true

# An account's balance updates with unformatted amounts, and what the web's
# confirmation dialog shows before one is saved. POST and PATCH
# /api/v1/valuations save them.
class Api::V1::AccountValuationsController < Api::V1::BaseController
  include Pagy::Backend
  include Api::V1::AccountLookup

  # entries.amount is decimal(19,4)
  AMOUNT_SCALE = 4
  AMOUNT_LIMIT = BigDecimal(10)**15

  before_action :ensure_read_scope
  before_action :set_account
  before_action :ensure_account_write_permission, only: :preview

  # GET /api/v1/accounts/:account_id/valuations
  def index
    @writable = account_writable?
    @per_page = safe_per_page_param
    @pagy, @entries = pagy(
      @account.entries.valuations.includes(:entryable).reverse_chronological,
      page: safe_page_param,
      limit: @per_page
    )

    render :index
  end

  # POST /api/v1/accounts/:account_id/valuations/preview
  def preview
    @amount = parse_decimal(preview_params[:amount])&.round(AMOUNT_SCALE)
    return render_validation_error("Amount must be a number") unless @amount && @amount.abs < AMOUNT_LIMIT

    @date = parse_date(preview_params[:date])
    return render_validation_error("Date must be a date up to today") unless @date&.between?(Entry.min_supported_date + 1, Date.current)

    entry = previewed_entry
    @replaced_entry = @account.entries.valuations.where.not(id: entry&.id).find_by(date: @date)
    return render_date_taken if entry && @replaced_entry

    @result = dry_run(entry)
    return render_validation_error(@result.error_message) unless @result.success?

    render :preview
  rescue ActiveRecord::RecordNotFound
    render_json({ error: "not_found", message: "Valuation not found" }, status: :not_found)
  end

  private

    def preview_params
      params.expect(valuation: [ :amount, :date, :valuation_id ])
    end

    def previewed_entry
      id = preview_params[:valuation_id].presence
      return unless id
      raise ActiveRecord::RecordNotFound unless valid_uuid?(id)

      @account.entries.valuations.find(id)
    end

    def dry_run(entry)
      if entry
        @account.update_reconciliation(entry, balance: @amount, date: @date, dry_run: true)
      else
        @account.create_reconciliation(balance: @amount, date: @date, dry_run: true)
      end
    end

    def render_date_taken
      message = "There is already a valuation on this date"
      render_json({ error: "date_taken", message: message, errors: [ message ] }, status: :unprocessable_entity)
    end
end
