# frozen_string_literal: true

# What the controllers that show and change bills and their payments share.
module Api::V1::BillChanges
  extend ActiveSupport::Concern

  # What Matcher::Explanation#signals can hold that is worth telling a person.
  MATCH_REASONS = %w[merchant name transfer reference amount date].freeze

  included do
    rescue_from ActiveRecord::RecordInvalid, with: :render_invalid_bill

    helper_method :occurrence_state, :can_change?, :can_see?, :visible_payments, :match_reasons
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def accessible_series
      current_resource_owner.family.recurring_transactions.accessible_by(current_resource_owner)
    end

    def accessible_occurrences
      current_resource_owner.family.recurring_occurrences
                            .joins(:recurring_transaction)
                            .merge(RecurringTransaction.accessible_by(current_resource_owner))
    end

    # Accountless series carry no account gate.
    def require_series_write_permission!(series, resource: "bill")
      require_api_account_permission!(series.account, :write, resource: resource) if series.account
    end

    # The models change a row in any state: marking a skipped one paid would
    # record a payment and leave it skipped. The web only offers what fits.
    def change_occurrence(from:, status: :ok)
      changed = @occurrence.with_lock do
        next false unless @occurrence.scheduled? == (from == :open)

        yield
        true
      end
      return render_occurrence(status: status) if changed

      render_invalid_state(from == :open ? "This bill is already closed" : "This bill is already open")
    end

    def render_occurrence(status: :ok)
      render "api/v1/recurring_occurrences/show", status: status
    end

    def render_invalid_state(message)
      render_json({ error: "invalid_state", message: message }, status: :unprocessable_entity)
    end

    def render_invalid_bill(exception)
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

    def can_change?(series)
      series.account_id.nil? || writable_account_ids.include?(series.account_id)
    end

    def can_see?(entry)
      visible_account_ids.include?(entry.account_id)
    end

    # A suggestion is about nothing but its transaction, so it goes with it. A
    # confirmed payment counts in the totals and stays, without the transaction.
    def visible_payments(occurrence)
      occurrence.allocations.reject { |payment| hidden_suggestion?(payment) }
    end

    def hidden_suggestion?(payment)
      payment.allocation_suggested? && payment.entry.present? && !can_see?(payment.entry)
    end

    def match_reasons(signals)
      present = signals.to_h.compact.stringify_keys
      MATCH_REASONS.select { |reason| present.key?(reason) }
    end

    def writable_account_ids
      @writable_account_ids ||= current_resource_owner.family.accounts.writable_by(current_resource_owner).pluck(:id).to_set
    end

    def visible_account_ids
      @visible_account_ids ||= current_resource_owner.family.accounts.accessible_by(current_resource_owner).pluck(:id).to_set
    end
end
