# frozen_string_literal: true

# Creates transfers as the web's form does, and removes them as its transfer
# drawer does.
class Api::V1::TransferChangesController < Api::V1::BaseController
  include Api::V1::TransferLookup
  include Api::V1::ExactJsonParams

  # entries.amount is numeric(19, 4): at most 15 digits before the point.
  MAX_AMOUNT = BigDecimal("999999999999999.9999")

  # Ruby also reads "1_000" as 1000, so the shape is checked before converting.
  # An exponent has at most 4 digits: a longer one can underflow to 0 or ask
  # for a number with millions of digits.
  NUMBER_FORMAT = /\A[+-]?(\d+(\.\d+)?|\.\d+)([eE][+-]?\d{1,4})?\z/

  # Enough for amount * rate to round back to the received amount it came from.
  RATE_DIGITS = 40

  InvalidParam = Class.new(StandardError)

  private_constant :MAX_AMOUNT, :NUMBER_FORMAT, :RATE_DIGITS, :InvalidParam

  before_action :ensure_write_scope
  before_action :set_transfer, only: :destroy

  # POST /api/v1/transfers
  #
  # Sending the same idempotency_key (a UUID) again returns the transfer it
  # already created.
  def create
    attributes = creation_attributes
    accounts = family.accounts.visible.accessible_by(current_resource_owner)
    source_account = accounts.find(parse_uuid(:from_account_id, required: true))
    destination_account = accounts.find(parse_uuid(:to_account_id, required: true))
    return unless require_api_account_permission!(source_account)
    return unless require_api_account_permission!(destination_account)

    raise InvalidParam, "A transfer needs two different accounts" if source_account == destination_account
    if attributes[:exchange_rate] && source_account.currency == destination_account.currency
      raise InvalidParam, "exchange_rate and received_amount only apply when the accounts use different currencies"
    end

    created = Transfer::Creator.new(
      family: family,
      source_account_id: source_account.id,
      destination_account_id: destination_account.id,
      **attributes
    ).create

    # Read again, as the sides were built before the transfer had an id
    @transfer = Transfer.find(created.id)
    render "api/v1/transfer_details/show", status: created.previously_new_record? ? :created : :ok
  rescue InvalidParam => e
    render_validation_error(e.message)
  rescue Money::ConversionError => e
    render_json({ error: "exchange_rate_unavailable", message: e.message, errors: [ e.message ] }, status: :unprocessable_entity)
  rescue Transfer::Creator::StaleIdempotencyKeyError
    message = "idempotency_key was already used for a different transfer"
    render_json({ error: "idempotency_key_conflict", message: message, errors: [ message ] }, status: :conflict)
  rescue ActiveRecord::RecordInvalid => e
    render_validation_error(e.record.errors.full_messages.to_sentence)
  rescue ActiveRecord::RangeError
    # amount * exchange_rate can overflow numeric(19, 4) even when each input fits.
    render_validation_error("amount (after applying exchange_rate) is out of range")
  end

  # DELETE /api/v1/transfers/:id
  #
  # Keeps both transactions, which count on their own again, and deletes the
  # transfer's fees. Answers with what is left of the transfer.
  def destroy
    unlinker = Transfer::Unlinker.new(@transfer, user: current_resource_owner)
    return unless require_api_account_permission!(unlinker.permission_account, resource: "transfer")

    entries = readable_entries_of(@transfer)
    fee_ids = @transfer.fee_transaction_ids
    unlinker.unlink!

    @removed_transaction_ids = fee_ids
    @transactions = Transaction.where(id: entries.map(&:entryable_id) - fee_ids).to_a
    render :destroy
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed => e
    Rails.logger.error("Failed to remove transfer #{params[:id]}: #{e.message}")
    render_validation_error("The transfer could not be removed")
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_transfer
      load_accessible_transfer(params[:id])
    end

    def creation_attributes
      amount = parse_number(:amount, required: true, greater_than: 0)
      {
        amount: amount,
        exchange_rate: parse_exchange_rate(amount),
        source_fee_amount: parse_number(:source_fee_amount, minimum: 0),
        destination_fee_amount: parse_number(:destination_fee_amount, minimum: 0),
        date: parse_transfer_date,
        tag_ids: parse_tag_ids,
        notes: parse_notes,
        idempotency_key: parse_uuid(:idempotency_key)
      }
    end

    # The raw request, checked to be an object. Nothing goes through `permit`,
    # which would drop an array or object from a one-value field without a word.
    def transfer_params
      @transfer_params ||= begin
        transfer = exact_json_param(:transfer)
        raise ActionController::ParameterMissing, :transfer if omitted?(transfer) || (transfer.is_a?(ActionController::Parameters) && transfer.empty?)
        raise InvalidParam, "transfer must be an object" unless transfer.is_a?(ActionController::Parameters)

        transfer
      end
    end

    # null and "" both mean the field was left out.
    def omitted?(raw)
      raw.nil? || (raw.is_a?(String) && raw.strip.empty?)
    end

    # Too many decimal places are rejected rather than rounded: a retry is
    # matched against the amount as sent, so a rounded amount would never match
    # the stored one.
    def parse_number(key, required: false, greater_than: nil, minimum: nil, decimals: 4)
      raw = transfer_params[key]
      if omitted?(raw)
        raise InvalidParam, "#{key} is required" if required
        return nil
      end

      text = raw.to_s.strip
      value = parse_decimal(text) if (raw.is_a?(String) || raw.is_a?(Numeric)) && text.match?(NUMBER_FORMAT)
      raise InvalidParam, "#{key} must be a number" unless value
      raise InvalidParam, "#{key} must be no larger than #{MAX_AMOUNT.to_s('F')}" if value.abs > MAX_AMOUNT
      raise InvalidParam, "#{key} can have at most #{decimals} decimal places" if decimals && value != value.round(decimals)
      raise InvalidParam, "#{key} must be greater than #{greater_than}" if greater_than && value <= greater_than
      raise InvalidParam, "#{key} must be at least #{minimum}" if minimum && value < minimum

      value
    end

    # As in the web form, either the rate or what arrives decides the other.
    def parse_exchange_rate(amount)
      exchange_rate = parse_number(:exchange_rate, greater_than: 0, decimals: nil)
      received_amount = parse_number(:received_amount, greater_than: 0)
      return exchange_rate unless received_amount
      raise InvalidParam, "Pass either exchange_rate or received_amount" if exchange_rate

      received_amount.div(amount, RATE_DIGITS)
    end

    # nil when the date was left out: Transfer::Creator then uses today for a
    # new transfer, and for a retry the day the first request was made.
    def parse_transfer_date
      raw = transfer_params[:date]
      return if omitted?(raw)

      parse_date(raw) || raise(InvalidParam, "date must be an ISO 8601 date (YYYY-MM-DD)")
    end

    # A value that is present but not a UUID is rejected, not dropped: for an
    # idempotency_key that would give a caller who thinks retries are safe a
    # duplicate. The case is folded because the Creator compares keys as text.
    def parse_uuid(key, required: false)
      raw = transfer_params[key]
      raise InvalidParam, "#{key} is required" if raw.nil? && required
      raise InvalidParam, "#{key} must be a UUID" unless raw.nil? || valid_uuid?(raw)

      raw&.downcase
    end

    def parse_tag_ids
      raw = transfer_params[:tag_ids]
      return [] if raw.nil?
      raise InvalidParam, "tag_ids must be an array of tag ids" unless raw.is_a?(Array) && raw.all? { |id| valid_uuid?(id) }

      ids = raw.map(&:downcase).uniq
      raise InvalidParam, "tag_ids includes a tag that does not exist" unless family.tags.where(id: ids).count == ids.size

      ids
    end

    def parse_notes
      raw = transfer_params[:notes]
      return if omitted?(raw)
      raise InvalidParam, "notes must be text" unless raw.is_a?(String) && raw.exclude?("\0")

      raw
    end
end
