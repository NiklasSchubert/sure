class RecurringOccurrencesController < ApplicationController
  include RecurringFeatureGuardable

  layout "settings"

  RANKED_SCAN_LIMIT = RecurringTransaction::PaymentCandidates::RANKED_SCAN_LIMIT

  before_action :ensure_recurring_enabled
  before_action :set_occurrence
  before_action :ensure_series_writable, only: %i[mark_paid skip reopen snooze override_amount]

  # The dialog is delivered into the shared <turbo-frame id="modal"> (see
  # RecurringTransactionsController#edit for the two-frames trap).
  def show
    @candidate_query = params[:q].to_s.strip
    @pending_suggestion = @occurrence.allocations.suggested.includes(:entry).first
    candidates = RecurringTransaction::PaymentCandidates.new(@occurrence, user: Current.user, scan_limit: RANKED_SCAN_LIMIT)
    @ranked_candidates = candidates.ranked
    # The amount-nearness list is the fallback, so it must not repeat what the
    # ranked list promoted.
    @other_entries = candidates.others(query: @candidate_query, except: @ranked_candidates.map(&:first))
    @remaining_by_entry = candidates.remaining_by_entry(@ranked_candidates.map(&:first) + @other_entries)

    render layout: dialog_layout
  end

  def mark_paid
    allocator.mark_paid!
    redirect_after_action t(".success")
  end

  def skip
    @occurrence.skip!
    redirect_after_action t(".success")
  end

  def reopen
    @occurrence.reopen!
    redirect_after_action t(".success")
  end

  def snooze
    until_date = Date.parse(params.require(:until))
    @occurrence.snooze!(until_date)
    redirect_after_action t(".success", date: l(until_date, format: :long))
  # TypeError covers non-scalar params (until[]=...), which Date.parse raises
  # on before ArgumentError gets a chance; both are the same user mistake.
  rescue ArgumentError, TypeError
    redirect_after_action t(".invalid_date"), alert: true
  end

  def override_amount
    @occurrence.override_amount!(params[:amount])
    redirect_after_action t(".success")
  end

  private
    def set_occurrence
      @occurrence = Current.family.recurring_occurrences
                           .joins(:recurring_transaction)
                           .merge(RecurringTransaction.accessible_by(Current.user))
                           .find(params[:id])
    end

    # Reading a shared bill is fine; changing its payment state is not. Sharing
    # is per account, so a read-only account share must not mutate. Accountless
    # series carry no account gate.
    def ensure_series_writable
      series = @occurrence.recurring_transaction
      return if series.account_id.nil?
      return if Account.writable_by(Current.user).where(id: series.account_id).exists?

      raise ActiveRecord::RecordNotFound
    end

    def allocator
      RecurringTransaction::Allocator.new(@occurrence)
    end

    def redirect_after_action(message, alert: false)
      flash[alert ? :alert : :notice] = message
      target = bills_path

      respond_to do |format|
        format.html { redirect_to target }
        format.turbo_stream { render turbo_stream: turbo_stream.action(:redirect, target) }
      end
    end
end
