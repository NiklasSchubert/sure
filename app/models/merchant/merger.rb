class Merchant::Merger
  class UnauthorizedMerchantError < StandardError; end

  # Two of the merchants have the same bill, and neither copy can go.
  class RecurringSeriesConflictError < StandardError
    def initialize(series, other)
      super(I18n.t(
        "models.merchant.merger.recurring_series_conflict",
        name: other.display_name,
        merchant: series.merchant.name,
        other_merchant: other.merchant.name
      ))
    end
  end

  attr_reader :family, :target_merchant, :source_merchants, :merged_count

  def initialize(family:, target_merchant:, source_merchants:)
    @family = family
    @target_merchant = target_merchant
    @merged_count = 0

    validate_merchant_belongs_to_family!(target_merchant, "Target merchant")

    sources = Array(source_merchants)
    sources.each { |m| validate_merchant_belongs_to_family!(m, "Source merchant '#{m.name}'") }

    @source_merchants = sources.reject { |m| m.id == target_merchant.id }
  end

  private

    def validate_merchant_belongs_to_family!(merchant, label)
      return if family_merchant_ids.include?(merchant.id)

      raise UnauthorizedMerchantError, "#{label} does not belong to this family"
    end

    def family_merchant_ids
      @family_merchant_ids ||= begin
        family_ids = family.merchants.pluck(:id)
        assigned_ids = family.assigned_merchants.pluck(:id)
        (family_ids + assigned_ids).uniq
      end
    end

    # Updates in SQL, so that no callback touches the payment history.
    def move_recurring_series!
      merchants = [ target_merchant, *source_merchants ]
      series_by_merchant = family.recurring_transactions.where(merchant_id: merchants).order(:id).lock.group_by(&:merchant_id)

      merchants.flat_map { |merchant| series_by_merchant.fetch(merchant.id, []) }
        .select(&:account_id)
        .group_by { |series| unique_key_without_merchant(series) }
        .each_value { |same_bill| same_bill.reduce { |kept, other| keep_one_of!(kept, other) } }

      family.recurring_transactions.where(merchant_id: source_merchants)
        .update_all(merchant_id: target_merchant.id, updated_at: Time.current)
    end

    # The columns of idx_recurring_txns_acct_merchant and
    # idx_recurring_txns_pair_merchant, which ignore series without an account.
    def unique_key_without_merchant(series)
      series.values_at(:account_id, :destination_account_id, :amount, :currency, :dedup_scope)
    end

    def keep_one_of!(series, other)
      dispensable = [ series, other ].select { |candidate| dispensable?(candidate) }
      raise RecurringSeriesConflictError.new(series, other) if dispensable.empty?

      # Of two, a dismissed bill outlasts a suggestion, or detection would offer it again
      dropped = dispensable.find(&:suggested?) || dispensable.last
      dropped.destroy!
      dropped == series ? other : series
    end

    # A dismissed bill or a suggestion, as long as nobody paid it
    def dispensable?(series)
      return false unless series.ended? || series.suggested?

      RecurringAllocation.confirmed.joins(:recurring_occurrence)
        .where(recurring_occurrences: { recurring_transaction_id: series.id }).none?
    end

  public

  def merge!
    return false if source_merchants.empty?

    Merchant.transaction do
      move_recurring_series!
      MerchantAlias.remember_merge!(family, sources: source_merchants, target: target_merchant)

      source_merchants.each do |source|
        scope = family.transactions.where(merchant_id: source.id)

        # Protect the manual reassignment from being reverted on the next
        # provider sync (issue #1977). Must run before the merchant_id update
        # so the scope still matches the source merchant.
        Entry.mark_user_modified_for_transactions!(scope)

        # Reassign family's transactions to target
        scope.update_all(merchant_id: target_merchant.id)

        # Delete FamilyMerchant, keep ProviderMerchant (it may be used by other families)
        if source.is_a?(FamilyMerchant)
          # Series loaded before they moved would be destroyed with it
          source.recurring_transactions.reset
          source.destroy!
        end

        @merged_count += 1
      end

      Rule.replace_merchant_references!(family, from: source_merchants.map(&:id), to: target_merchant.id)
    end

    true
  end
end
