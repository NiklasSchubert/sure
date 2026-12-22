# frozen_string_literal: true

# The occurrences the web's Bills overview lists, and what can be done to one.
class Api::V1::RecurringOccurrencesController < Api::V1::BaseController
  include Pagy::Backend
  include Api::V1::RecurringFeatureGuard

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, except: :index
  before_action :ensure_recurring_enabled
  before_action :set_occurrence, except: :index
  before_action :ensure_series_writable, except: :index

  rescue_from ActiveRecord::RecordInvalid, with: :render_invalid_occurrence

  helper_method :occurrence_state, :can_change?

  # GET /api/v1/recurring_occurrences
  def index
    overview = RecurringTransaction::BillsOverview.new(current_resource_owner.family, user: current_resource_owner)
    overview.materialize_missing_occurrences

    @per_page = safe_per_page_param
    @pagy, @occurrences = pagy(listed_occurrences(overview), page: safe_page_param, limit: @per_page)
    RecurringOccurrence.preload_confirmed_allocated(@occurrences)
  end

  # POST /api/v1/recurring_occurrences/:id/mark_paid
  def mark_paid
    change_occurrence(from: :open) do
      earlier_payment_ids = @occurrence.allocations.ids
      RecurringTransaction::Allocator.new(@occurrence).mark_paid!
      @recorded_payment_id = @occurrence.allocations.where.not(id: earlier_payment_ids).pick(:id)
    end
  end

  # POST /api/v1/recurring_occurrences/:id/skip
  def skip
    change_occurrence(from: :open) { @occurrence.skip! }
  end

  # POST /api/v1/recurring_occurrences/:id/reopen
  def reopen
    change_occurrence(from: :closed) do
      discard_recorded_payment
      @occurrence.reopen!
      @occurrence.override_amount!(nil) if restore_amount?
    end
  end

  # PATCH /api/v1/recurring_occurrences/:id/snooze
  def snooze
    until_date = parse_date(params[:until])
    return render_validation_error(t("recurring_occurrences.snooze.invalid_date")) unless until_date

    change_occurrence(from: :open) { @occurrence.snooze!(until_date) }
  end

  # PATCH /api/v1/recurring_occurrences/:id/override_amount
  def override_amount
    amount = parse_decimal(params[:amount])
    return render_validation_error("Amount must be a number") unless amount

    change_occurrence(from: :open) { @occurrence.override_amount!(amount) }
  rescue ActiveRecord::RangeError
    render_validation_error("Amount is too large")
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_occurrence
      @occurrence = current_resource_owner.family.recurring_occurrences
                                          .joins(:recurring_transaction)
                                          .merge(RecurringTransaction.accessible_by(current_resource_owner))
                                          .find(params[:id])
    end

    # Accountless series carry no account gate.
    def ensure_series_writable
      account = @occurrence.recurring_transaction.account
      require_api_account_permission!(account, :write, resource: "bill") if account
    end

    # The overview shows closed rows only inside this month.
    def listed_occurrences(overview)
      occurrences = overview.occurrences
      closed_this_month = occurrences.where(status: %i[paid skipped])
                                     .where("#{RecurringOccurrence::EFFECTIVE_DUE_ON_SQL} <= ?", Date.current.end_of_month)

      occurrences.open_status.or(closed_this_month)
                 .includes(recurring_transaction: %i[account merchant])
                 .order(Arel.sql(RecurringOccurrence::EFFECTIVE_DUE_ON_SQL), :id)
    end

    # The model changes a row in any state: marking a skipped one paid would
    # record a payment and leave it skipped. The web only offers what fits.
    def change_occurrence(from:)
      changed = @occurrence.with_lock do
        next false unless @occurrence.scheduled? == (from == :open)

        yield
        true
      end
      return render :show if changed

      render_json({
        error: "invalid_state",
        message: from == :open ? "This bill is already closed" : "This bill is already open"
      }, status: :unprocessable_entity)
    end

    # Reopening alone keeps the payment mark_paid recorded, so the bill would be
    # open with nothing left to pay. A client undoing mark_paid names it.
    def discard_recorded_payment
      return if params[:discard_payment_id].blank?

      payment = @occurrence.allocations.confirmed.from_user_created
                           .find_by(id: params[:discard_payment_id], entry_id: nil)
      RecurringTransaction::Allocator.new(@occurrence).unallocate!(payment) if payment
    end

    # Closing pins the amount and reopening keeps it, so the row would no longer
    # follow its bill. A client undoing the closing asks to have it unpinned.
    def restore_amount?
      ActiveModel::Type::Boolean.new.cast(params[:restore_amount])
    end

    def render_invalid_occurrence(exception)
      render_json({
        error: "validation_failed",
        message: "The bill could not be changed",
        errors: exception.record.errors.full_messages
      }, status: :unprocessable_entity)
    end

    def occurrence_state(occurrence)
      return occurrence.status unless occurrence.scheduled?
      return "paused" unless occurrence.recurring_transaction.active?
      return "overdue" if occurrence.overdue?
      return "partial" if occurrence.partially_paid?

      occurrence.derived_state.to_s
    end

    def can_change?(occurrence)
      account_id = occurrence.recurring_transaction.account_id
      account_id.nil? || writable_account_ids.include?(account_id)
    end

    def writable_account_ids
      @writable_account_ids ||= current_resource_owner.family.accounts.writable_by(current_resource_owner).pluck(:id).to_set
    end
end
