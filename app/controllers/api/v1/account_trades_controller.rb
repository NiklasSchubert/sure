# frozen_string_literal: true

# An account's trades with unformatted figures, and the edits the web's trade
# drawer offers. POST /api/v1/trades and DELETE /api/v1/trades/:id do the rest.
class Api::V1::AccountTradesController < Api::V1::BaseController
  include Pagy::Backend
  include Api::V1::AccountLookup

  InvalidTradeError = Class.new(StandardError)
  private_constant :InvalidTradeError

  NATURES = %w[inflow outflow].freeze
  SHARE_FIELDS = %i[qty price fee nature].freeze

  # What the columns hold: entries.amount and trades.fee are decimal(19,4),
  # trades.qty is decimal(34,18) and trades.price decimal(19,10)
  AMOUNT_LIMIT = BigDecimal(10)**15
  SCALES = { amount: 4, fee: 4, qty: 18, price: 10 }.freeze
  LIMITS = { amount: AMOUNT_LIMIT, fee: AMOUNT_LIMIT, qty: BigDecimal(10)**16, price: BigDecimal(10)**9 }.freeze

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, only: :update
  before_action :set_account
  before_action :ensure_account_write_permission, only: :update

  # GET /api/v1/accounts/:account_id/trades
  def index
    @writable = account_writable?
    @securities = @account.traded_standard_securities
    @per_page = safe_per_page_param
    @pagy, @entries = pagy(
      trade_entries.includes(entryable: :security).reverse_chronological,
      page: safe_page_param,
      limit: @per_page
    )

    render :index
  end

  # PATCH /api/v1/accounts/:account_id/trades/:id
  def update
    @entry = find_entry
    attributes = Trade::EditAttributes.new(@entry, submitted_attributes).to_update
    raise InvalidTradeError, "The trade is too large" if attributes[:amount].to_d.abs >= AMOUNT_LIMIT

    if save(attributes)
      @entry.reload
      render :update
    else
      render_not_updated(@entry.errors.full_messages)
    end
  rescue InvalidTradeError => e
    render_validation_error(e.message)
  rescue ActiveRecord::RecordInvalid => e
    render_not_updated(e.record.errors.full_messages)
  rescue ActiveRecord::RecordNotFound
    render_json({ error: "not_found", message: "Trade not found" }, status: :not_found)
  end

  private

    def trade_entries
      @account.entries.where(entryable_type: "Trade")
    end

    def find_entry
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      trade_entries.find_by!(entryable_id: params[:id])
    end

    # An edit that changes nothing must not protect the trade from its provider
    def save(attributes)
      changed = false
      saved = Entry.transaction do
        next false unless @entry.update(attributes)

        changed = @entry.saved_changes.any? || @entry.entryable.saved_changes.any?
        if changed
          @entry.lock_saved_attributes!
          @entry.mark_user_modified!
        end
        true
      end
      @entry.sync_account_later if changed
      saved
    end

    def trade_params
      @trade_params ||= params.expect(trade: [ :date, :notes, :excluded, :amount, *SHARE_FIELDS ])
    end

    def submitted_attributes
      submitted = ActiveSupport::HashWithIndifferentAccess.new
      submitted[:date] = submitted_date if trade_params.key?(:date)
      submitted[:notes] = trade_params[:notes].presence if trade_params.key?(:notes)
      submitted[:excluded] = submitted_excluded if trade_params.key?(:excluded)
      submitted[:amount] = submitted_amount if trade_params.key?(:amount)
      submitted.merge!(submitted_shares) if SHARE_FIELDS.any? { |field| trade_params.key?(field) }
      submitted
    end

    def submitted_date
      parse_date(trade_params[:date]) || raise(InvalidTradeError, "Date must be a date")
    end

    def submitted_excluded
      excluded = trade_params[:excluded]
      raise InvalidTradeError, "Excluded must be true or false" unless [ true, false ].include?(excluded)

      excluded
    end

    # Dividends, interest and the like. The amount comes without its sign, as
    # in the web's form.
    def submitted_amount
      raise InvalidTradeError, "The amount follows from quantity, price and fee" unless trade.qty.zero?

      amount = submitted_decimal(:amount)
      @entry.amount.negative? ? -amount : amount
    end

    # The four belong together: what the request leaves out stays as it is.
    def submitted_shares
      raise InvalidTradeError, "This trade has no quantity" if trade.qty.zero?

      nature = trade_params.fetch(:nature) { trade.sell? ? "inflow" : "outflow" }
      raise InvalidTradeError, "Nature must be one of: #{NATURES.join(', ')}" unless NATURES.include?(nature)

      qty = trade_params.key?(:qty) ? submitted_decimal(:qty) : trade.qty.abs
      raise InvalidTradeError, "Quantity must be positive" unless qty.positive?

      price = trade_params.key?(:price) ? submitted_decimal(:price) : trade.price
      fee = trade_params.key?(:fee) ? submitted_decimal(:fee) : trade.fee
      { nature: nature, entryable_attributes: { id: trade.id, qty: qty, price: price, fee: fee } }
    end

    # Rounded as the column will, so that what is checked is what gets stored.
    def submitted_decimal(field)
      value = parse_decimal(trade_params[field])&.round(SCALES.fetch(field))
      raise InvalidTradeError, "#{field.to_s.humanize} must be a number of at least 0" unless value && value >= 0 && value < LIMITS.fetch(field)

      value
    end

    def render_not_updated(errors)
      render_json({
        error: "validation_failed",
        message: "Trade could not be updated",
        errors: errors
      }, status: :unprocessable_entity)
    end

    def trade
      @entry.trade
    end
end
