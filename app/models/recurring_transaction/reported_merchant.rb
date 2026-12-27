class RecurringTransaction
  # Tells apart the bills a payment fits after a name of the family led it to another
  # merchant: the one it was reported under comes first.
  class ReportedMerchant
    def initialize(family)
      @family = family
    end

    # Whether the payment belongs to this merchant's bills. It does not when a bill of
    # a merchant it was reported under before fits as well.
    def counts_for?(entry, merchant_id)
      merchant_ids = entry.entryable.reported_merchant_ids
      return false unless merchant_ids.include?(merchant_id)

      merchant_ids.take_while { |id| id != merchant_id }.none? { |id| bill_for?(entry, id) }
    end

    # The merchant whose bills the payment belongs to
    def of(entry)
      merchant_ids = entry.entryable.reported_merchant_ids
      merchant_ids[0...-1].find { |id| bill_for?(entry, id) } || merchant_ids.last
    end

    private
      attr_reader :family

      def bill_for?(entry, merchant_id)
        bills_by_merchant.fetch(merchant_id, []).any? { |bill| fits?(bill, entry) }
      end

      def bills_by_merchant
        @bills_by_merchant ||= family.recurring_transactions
          .where.not(merchant_id: nil).where.not(status: "ended").where(destination_account_id: nil)
          .includes(:recurrence_rules).reject(&:reference_only?).group_by(&:merchant_id)
      end

      def fits?(bill, entry)
        return false unless bill.currency == entry.currency && [ nil, entry.account_id ].include?(bill.account_id)

        tolerance = bill.amount.abs * bill.amount_tolerance_pct / 100
        (entry.amount - bill.amount).abs <= tolerance && bill.schedule.matches_day?(entry.date)
      end
  end
end
