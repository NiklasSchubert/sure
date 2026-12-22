# frozen_string_literal: true

# The payments of one due date. Every change goes through the Allocator and
# answers with the occurrence it left behind.
class Api::V1::RecurringPaymentsController < Api::V1::BaseController
  include Api::V1::RecurringFeatureGuard
  include Api::V1::BillChanges

  before_action :ensure_write_scope
  before_action :ensure_recurring_enabled
  before_action :set_occurrence, only: :create
  before_action :set_payment, except: :create
  before_action :ensure_series_writable
  before_action :read_payment, only: :create

  rescue_from RecurringTransaction::Allocator::OverAllocationError,
              RecurringTransaction::Allocator::MissingRateError,
              ActiveRecord::RecordNotUnique,
              with: :render_allocation_error
  rescue_from ActiveRecord::RangeError, with: :render_amount_too_large

  # POST /api/v1/recurring_occurrences/:recurring_occurrence_id/payments
  def create
    change_occurrence(from: :open, status: :created) do
      payment = allocator.allocate!(entry: @entry, amount: @amount, paid_on: @paid_on, categorize: annotatable?(@entry))
      @recorded_payment_id = payment.id
    end
  end

  # DELETE /api/v1/recurring_payments/:id
  def destroy
    allocator.unallocate!(@payment)
    render_occurrence
  end

  # POST /api/v1/recurring_payments/:id/confirm
  def confirm
    decide_suggestion do
      # It would record a payment and leave the bill closed as unpaid.
      next false if @occurrence.skipped? || @occurrence.missed?

      allocator.confirm_suggestion!(@payment, categorize: annotatable?(@payment.entry))
      true
    end
  end

  # POST /api/v1/recurring_payments/:id/reject
  def reject
    decide_suggestion do
      allocator.reject_suggestion!(@payment)
      true
    end
  end

  private

    def set_occurrence
      @occurrence = accessible_occurrences.find(params[:recurring_occurrence_id])
    end

    def set_payment
      @payment = RecurringAllocation.where(recurring_occurrence_id: accessible_occurrences.select(:id)).find(params[:id])
      raise ActiveRecord::RecordNotFound if hidden_suggestion?(@payment)

      @occurrence = @payment.recurring_occurrence
    end

    def ensure_series_writable
      require_series_write_permission!(@occurrence.recurring_transaction, resource: "payment")
    end

    def allocator
      RecurringTransaction::Allocator.new(@occurrence)
    end

    # Linking only needs read access to the transaction; setting its category
    # needs the right to annotate it.
    def annotatable?(entry)
      entry.nil? || Current.annotatable_entries.exists?(id: entry.id)
    end

    def read_payment
      transaction_id, amount, paid_on = params.values_at(:transaction_id, :amount, :paid_on).map(&:presence)

      if transaction_id
        @entry = visible_transaction_entry(transaction_id)
        return render_refusal("transaction_not_found", "Transaction not found") unless @entry
      elsif amount.nil?
        return render_validation_error("Pass a transaction_id or an amount")
      end

      if amount
        @amount = parse_decimal(amount)
        return render_validation_error("Amount must be a number above 0") unless @amount&.positive?
        return render_validation_error("Amount has too many decimal places") unless RecurringTransaction.storable_amount?(@amount)
      end

      if paid_on
        @paid_on = parse_date(paid_on)
        render_validation_error("paid_on must be a YYYY-MM-DD date") unless @paid_on
      end
    end

    def visible_transaction_entry(transaction_id)
      return unless valid_uuid?(transaction_id)

      Current.accessible_entries.find_by(entryable_type: "Transaction", entryable_id: transaction_id)
    end

    def decide_suggestion
      decided = @occurrence.with_lock do
        @payment.reload.allocation_suggested? && yield
      end
      return render_occurrence if decided

      render_invalid_state("This payment can no longer be reviewed")
    end

    def render_allocation_error(exception)
      code = allocation_error_code(exception)
      render_refusal(code, t("recurring_allocations.#{code}"))
    end

    # The subclasses before OverAllocationError, which would otherwise claim them.
    def allocation_error_code(exception)
      case exception
      when RecurringTransaction::Allocator::AlreadyAllocatedError, ActiveRecord::RecordNotUnique then "already_allocated"
      when RecurringTransaction::Allocator::EntryExhaustedError then "entry_exhausted"
      when RecurringTransaction::Allocator::SplitCounterpartAllocatedError then "split_counterpart_allocated"
      when RecurringTransaction::Allocator::MissingRateError then "missing_rate"
      else "over_allocation"
      end
    end

    def render_refusal(code, message)
      render_json({ error: code, message: message }, status: :unprocessable_entity)
    end

    def render_amount_too_large
      render_validation_error("Amount is too large")
    end
end
