class RecurringTransaction
  # The transactions offered as the payment for one occurrence, limited to what
  # the user may see.
  class PaymentCandidates
    # How many entries the ranked pass will score in Ruby, and how many of each
    # list survives to the view.
    RANKED_SCAN_LIMIT = 200
    RANKED_SHOWN = 6
    FALLBACK_SHOWN = 15

    def initialize(occurrence, user:, scan_limit: RANKED_SCAN_LIMIT)
      @occurrence = occurrence
      @user = user
      @scan_limit = scan_limit
    end

    # Ranked by the same engine that decides auto-links, so the picker and the
    # pipeline agree on what a match is, and the rejection table is honoured.
    #
    # Entries already allocated to another occurrence are deliberately kept: one
    # charge can legitimately pay two bills, which is why
    # Allocator#guard_entry_capacity! exists. Over-allocation is refused at
    # write time, never hidden at read time.
    def ranked
      series = occurrence.recurring_transaction
      matcher = Matcher.new(occurrence.family)

      # preload, not includes: entryable is polymorphic so it can never be
      # joined, and naming it keeps the raw transactions join above out of
      # Rails' eager-load machinery.
      eligible = candidate_scope
        .not_excluded_or_split_parent
        .where.not(id: RecurringMatchRejection.where(recurring_transaction: series).select(:entry_id))
        .preload(entryable: :merchant_match_enrichment)
      scope = eligible.where(date: candidate_window).limit(scan_limit)

      identity_scope = if series.merchant_id.present?
        scope.where(Transaction.reported_under_sql(series.merchant_id))
      else
        patterns = matcher_name_patterns(series)
        patterns.empty? ? scope.none : scope.where("entries.name ILIKE ANY (ARRAY[?])", patterns)
      end

      entries = (identity_scope.to_a + reference_candidates(series, eligible)).uniq(&:id)
      scored = entries.filter_map do |entry|
        explanation = matcher.explain(occurrence, entry)
        [ entry, explanation ] if explanation
      end

      # A reference match leads, as it does in the matcher, then confidence.
      scored.sort_by { |_entry, explanation| [ explanation.signals.key?(:reference) ? 0 : 1, -explanation.confidence ] }.first(RANKED_SHOWN)
    end

    # Entries a user would plausibly attach by hand, ordered by how close the
    # amount is rather than by how recent the transaction is. A bill is nearly
    # always settled by a charge for its own amount, so date order buried the
    # right answer: on a $6.44 bill with 77 candidates in the window, all four
    # near-amount matches sat outside the fifteen shown.
    #
    # This is the fallback now -- what you browse when the ranked list did not
    # have it. A search looks past the date window entirely, because the
    # payment being hunted for is usually the one the window already excluded.
    def others(query: nil, except: [])
      scope = if query.present?
        candidate_scope.where("entries.name ILIKE :q OR entries.notes ILIKE :q", q: "%#{ActiveRecord::Base.sanitize_sql_like(query)}%")
      else
        candidate_scope.where(date: candidate_window)
      end

      # The extra fetch keeps the list full after subtraction.
      nearest = scope.order(candidate_relevance_sql).limit(FALLBACK_SHOWN + RANKED_SHOWN)
      nearest.reject { |entry| except.include?(entry) }.first(FALLBACK_SHOWN)
    end

    # What other bills leave of each entry; entries no bill uses are omitted.
    def remaining_by_entry(entries)
      Allocator.remaining_by_entry(
        entries,
        # A bill hidden from this user must not show through what it took.
        allocations: RecurringAllocation.joins(recurring_occurrence: :recurring_transaction)
                                        .merge(RecurringTransaction.accessible_by(user))
      )
    end

    private
      attr_reader :occurrence, :user, :scan_limit

      # Hard filters both lists share: right account, sign, currency, a real
      # transaction, not already allocated to THIS occurrence. Cross-currency
      # attaches go through an explicit amount instead.
      #
      # The raw join is load-bearing: every `where(transactions: {...})` below is
      # only legal because it puts that table in the query.
      def candidate_scope
        series = occurrence.recurring_transaction
        # Accountless bills fall back to the accounts this user can see, never
        # the whole family: sharing is per account, and the drawer would
        # otherwise print entries from accounts that were never shared.
        base = if series.account.present?
          series.account.entries
        else
          occurrence.family.entries.where(account_id: Account.accessible_by(user).select(:id))
        end
        sign = series.amount.negative? ? "entries.amount < 0" : "entries.amount > 0"

        scope = base
          .where(entryable_type: "Transaction")
          .where(currency: occurrence.currency)
          .where(sign)
          .where.not(id: occurrence.allocations.where.not(entry_id: nil).select(:entry_id))
          .joins("INNER JOIN transactions ON transactions.id = entries.entryable_id")

        return scope if series.transfer?

        scope.where.not(transactions: { kind: Transaction::TRANSFER_KINDS })
      end

      # Shared by both lists so they cannot disagree about which dates exist.
      def candidate_window
        (occurrence.due_on - 40)..[ occurrence.due_on + 40, Date.current ].min
      end

      # Payments whose note carries the bill's bank reference match whatever their
      # name or date, so the ranked list offers them too.
      def reference_candidates(series, eligible)
        needle = series.bank_reference && Matcher.normalize_name(series.bank_reference)
        return [] if needle.blank? || needle.length < Matcher::MIN_REFERENCE_LENGTH

        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(needle).gsub(/\s+/, '%')}%"
        nearest_first = Arel.sql(ActiveRecord::Base.sanitize_sql_array([ "ABS(entries.date - ?) ASC", occurrence.due_on ]))
        scope = eligible.where("entries.date <= ?", Date.current).order(nearest_first).limit(scan_limit)
        Matcher.with_note_patterns(scope, [ pattern ]).to_a
      end

      # The names the matcher itself would recognize: the series' own name plus
      # any alias a manual attach has taught it.
      def matcher_name_patterns(series)
        ([ series.name, series.matcher_name ] + Array(series.matcher_hints["name_aliases"]))
          .compact_blank
          .map { |name| "%#{ActiveRecord::Base.sanitize_sql_like(name)}%" }
      end

      def candidate_relevance_sql
        remaining = occurrence.remaining_amount
        target = remaining.positive? ? remaining : occurrence.resolved_expected_amount

        Arel.sql(
          ActiveRecord::Base.sanitize_sql_array([
            "ABS(ABS(entries.amount) - ?) ASC, ABS(entries.date - ?) ASC, entries.date DESC",
            target, occurrence.due_on
          ])
        )
      end
  end
end
