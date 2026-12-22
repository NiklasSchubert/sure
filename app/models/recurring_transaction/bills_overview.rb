class RecurringTransaction
  # The occurrences one user's Bills overview is built from, for the web page
  # and the API alike.
  class BillsOverview
    HORIZON_DAYS = 90

    def initialize(family, user:)
      @family = family
      @user = user
    end

    # Open occurrences through the horizon plus everything closed this
    # month, for every payable series (bills, subscriptions, and debt
    # payments alike). Closed rows count from their snoozed date, the one
    # the overview lists them by.
    def occurrences
      family.recurring_occurrences
            .where(recurring_transaction_id: payable_series_ids)
            .where("#{RecurringOccurrence::EFFECTIVE_DUE_ON_SQL} >= ? OR recurring_occurrences.status = 'scheduled'", Date.current.beginning_of_month)
            .where("recurring_occurrences.due_on <= ?", Date.current + HORIZON_DAYS)
    end

    # Inactive series ride along so their leftover open occurrences can render
    # as Dormant instead of haunting Past Due.
    def payable_series_ids
      family.recurring_transactions
            .where(status: %w[active inactive])
            .obligations(%w[CreditCard Loan])
            .accessible_by(user)
            .select(:id)
    end

    # An upgraded instance can arrive with series but no occurrence rows,
    # because nothing under the old build ever materialized them. One inline,
    # idempotent generation covers every view. The cache is a cost gate, not
    # correctness -- the none? probe stays authoritative; the guard only stops
    # an all-ended-series family from re-running generation on every GET.
    #
    # Family-wide, not user-scoped: occurrence materialization is the same
    # machinery the sync job runs, and a partial per-user generation would
    # leave the family half-materialized forever.
    def materialize_missing_occurrences
      cache_key = "bills:materialized:#{family.id}"
      return unless family.recurring_occurrences.none? && !Rails.cache.read(cache_key)

      family.recurring_transactions.active.find_each do |series|
        OccurrenceGenerator.new(series).generate!
      end
      Rails.cache.write(cache_key, true, expires_in: 12.hours)
    end

    private
      attr_reader :family, :user
  end
end
