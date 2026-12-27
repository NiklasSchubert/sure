# What a merchant alias means for transactions that are already there. Only those a
# user may change the merchant of; new ones from the bank follow the alias anyway.
class MerchantAlias::ExistingTransactions
  BATCH_SIZE = 1_000
  PREVIEW_SIZE = 50

  # @param user nil when nobody asked: then on all accounts, but only those of the
  #   merchant, and without those of which a match was undone
  def initialize(merchant_alias, user:, merchant: nil)
    @merchant_alias = merchant_alias
    @user = user
    @merchant = merchant
  end

  # Those "apply" would change. Merchants that a person or a rule chose stay.
  def matching
    @matching ||= begin
      of_merchants = not_matched.where(merchant_id: matching_merchant_ids)
      ids = PG::TextEncoder::Array.new.encode(unassigned_ids + rematched_ids)
      of_merchants.or(changeable.where("transactions.id = ANY(?::uuid[])", ids))
    end
  end

  # The newest of those "apply" would change
  def preview
    matching.includes(:merchant, entry: :account).order("entries.date DESC", :id).limit(PREVIEW_SIZE).to_a
  end

  # @return [Integer] how many changed
  def apply!
    Transaction.transaction do
      ids = matching.pluck(:id)
      ids.each_slice(BATCH_SIZE).sum { |batch| apply_batch!(batch) }
    end
  end

  # @return [Integer] how many changed
  def undo!
    Transaction::MerchantMatch.undo!(family, matched)
  end

  # Those that have their merchant because of this alias.
  def matched
    in_accounts = Transaction.joins(:entry).where(entries: { account_id: changeable_accounts.select(:id) })
    Transaction::MerchantMatch.current(in_accounts, alias_id: merchant_alias.id)
  end

  private
    # The merchant is as the last automatic source left it. Merging, converting and
    # unlinking merchants change it without locking it. Without a merchant and any such
    # source nobody has decided yet: clearing one locks it, unlinking leaves a source.
    MERCHANT_SET_AUTOMATICALLY_SQL = <<~SQL.squish.freeze
      COALESCE(transactions.merchant_id::text, '') = COALESCE((
        SELECT COALESCE(de.value #>> '{}', '') FROM data_enrichments de
        WHERE de.enrichable_type = 'Transaction' AND de.enrichable_id = transactions.id AND de.attribute_name = 'merchant_id'
        ORDER BY de.updated_at DESC LIMIT 1
      ), '')
    SQL
    private_constant :MERCHANT_SET_AUTOMATICALLY_SQL

    attr_reader :merchant_alias, :user, :merchant

    def family
      merchant_alias.family
    end

    def changeable_accounts
      user ? family.accounts.annotatable_by(user) : family.accounts
    end

    def changeable
      user ? changeable_on_request : changeable_on_request.where(merchant: merchant).where.not(id: undone_ids)
    end

    def undone_ids
      DataEnrichment.where(enrichable_type: "Transaction", attribute_name: "merchant_id", source: Transaction::MerchantMatch::SOURCE)
        .where("metadata @> ?", { undone: true }.to_json).select(:enrichable_id)
    end

    def changeable_on_request
      Transaction.joins(:entry).merge(Entry.excluding_split_parents)
        .where(entries: { account_id: changeable_accounts.visible.select(:id) })
        .where.not(kind: Transaction::TRANSFER_KINDS)
        .where("transactions.merchant_id IS DISTINCT FROM ?", merchant_alias.merchant_id)
        .without_user_merchant_lock
        .where.not(Transaction.enriched_from_sql("merchant_id", "rule"))
        .where("entries.user_modified = FALSE OR #{MERCHANT_SET_AUTOMATICALLY_SQL}")
    end

    def not_matched
      changeable.where.not(matched_by_any_alias_sql)
    end

    def matched_by_any_alias_sql
      Transaction.enriched_from_sql("merchant_id", Transaction::MerchantMatch::SOURCE)
    end

    def matching_merchant_ids
      Merchant.where(id: not_matched.select(:merchant_id)).pluck(:id, :name)
        .filter_map { |id, name| id if decided_by_alias?(merchant_name: name) }
    end

    def unassigned_ids
      changeable.where(merchant_id: nil).pluck(:id, "entries.name")
        .filter_map { |id, name| id if decided_by_alias?(merchant_name: nil, transaction_name: name) }
    end

    # Matched to another merchant so far. What the bank reported decides again, as
    # it does for new transactions.
    def rematched_ids
      changeable.where(matched_by_any_alias_sql).joins(:merchant_match_enrichment)
        .pluck(:id, Arel.sql("data_enrichments.metadata->>'original_merchant_name'"), "entries.name")
        .filter_map { |id, merchant_name, name| id if decided_by_alias?(merchant_name: merchant_name, transaction_name: name) }
    end

    def decided_by_alias?(**names)
      resolver.resolve(**names)&.alias_id == merchant_alias.id
    end

    def resolver
      @resolver ||= Merchant::NameResolver.new(family)
    end

    def apply_batch!(ids)
      # Again under the lock, as the user may have chosen a merchant meanwhile
      unlocked = Transaction.where(id: ids).without_user_merchant_lock.lock
        .includes(:merchant, :entry, :merchant_match_enrichment).to_a
      now = Time.current
      matches = unlocked.filter_map do |transaction|
        decision = resolver.resolve(merchant_name: deciding_name(transaction), transaction_name: transaction.entry.name)
        next unless decision&.alias_id == merchant_alias.id

        metadata = decision.reason.merge(origin_of(transaction))
        metadata = metadata.merge("locked_automatically" => true) if transaction.locked?(:merchant_id)
        {
          enrichable_type: "Transaction", enrichable_id: transaction.id, attribute_name: "merchant_id",
          source: Transaction::MerchantMatch::SOURCE, value: merchant_alias.merchant_id,
          metadata: metadata, created_at: now, updated_at: now
        }
      end
      return 0 if matches.empty?

      changed_ids = matches.pluck(:enrichable_id)
      DataEnrichment.upsert_all(
        matches, unique_by: %i[enrichable_id enrichable_type source attribute_name], update_only: %i[value metadata]
      )
      Transaction.where(id: changed_ids).update_all(merchant_id: merchant_alias.merchant_id, updated_at: now)
      Entry.where(entryable_type: "Transaction", entryable_id: changed_ids).touch_all
      matches.size
    end

    def deciding_name(transaction)
      match = transaction.current_merchant_match
      match ? match.original_merchant_name : transaction.merchant&.name
    end

    # The merchant that was reported first, whatever matches made of it since
    def origin_of(transaction)
      match = Transaction::MerchantMatch.new(transaction, transaction.merchant_match_enrichment) if transaction.merchant_match_enrichment
      if match&.current? || match&.undone_to_current_merchant?
        origin = { "original_merchant_id" => match.original_merchant_id, "original_merchant_name" => match.original_merchant_name }
        led_on = match.undone? && transaction.merchant_id != match.original_merchant_id
        return led_on ? origin.merge("via_merchant_id" => transaction.merchant_id, "via_merchant_name" => transaction.merchant.name) : origin
      end

      { "original_merchant_id" => transaction.merchant_id, "original_merchant_name" => transaction.merchant&.name }
    end
end
