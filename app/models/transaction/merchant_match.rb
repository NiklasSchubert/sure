# Why a transaction got its merchant automatically, read from its DataEnrichment.
class Transaction::MerchantMatch
  SOURCE = "merchant_alias"
  BATCH_SIZE = 1_000

  class << self
    # Transactions whose merchant is still the matched one.
    def current(transactions, alias_id: nil)
      metadata = { alias_id: alias_id } if alias_id
      transactions.where(Transaction.enriched_from_sql("merchant_id", SOURCE, metadata: metadata))
    end

    # Takes the last step of a match back: to the merchant a merge had led to, or else
    # to the original one. None when there was none or it is gone. The transactions
    # are not matched again on their own.
    #
    # @param lock also keeps rules, the AI and an explicit "apply" away
    # @return [Integer] how many changed
    def undo!(family, transactions, lock: false)
      Transaction.transaction do
        ids = current(Transaction.where(id: transactions.select(:id))).lock.pluck(:id)
        ids.each_slice(BATCH_SIZE) { |batch| undo_batch!(family, batch, lock: lock) }
        ids.size
      end
    end

    # Keeps matches when all transactions of their merchant move to another record
    # of it. Runs after the move.
    def follow_merchant!(family, from:, to:)
      enrichments_of(family.transactions.where(merchant_id: to.id).select(:id)).where(value: from.id).update_all(value: to.id)
    end

    private
      # Undone matches keep the merchant they went back to as their value, so that
      # it still counts as set automatically.
      def undo_batch!(family, transaction_ids, lock:)
        enrichments = enrichments_of(transaction_ids)
        previous_ids = enrichments
          .pluck(:enrichable_id, Arel.sql("metadata->>'via_merchant_id'"), Arel.sql("metadata->>'original_merchant_id'"))
          .to_h { |id, *merchant_ids| [ id, merchant_ids.compact ] }
        available_ids = Merchant.where(id: previous_ids.values.flatten.uniq)
          .merge(Merchant.where(type: "ProviderMerchant").or(Merchant.where(family_id: family.id))).pluck(:id).to_set
        locked_automatically = enrichments.where("metadata @> ?", { locked_automatically: true }.to_json).pluck(:enrichable_id)
        now = Time.current

        transaction_ids.group_by { |id| previous_ids[id].find { |merchant_id| available_ids.include?(merchant_id) } }.each do |merchant_id, ids|
          Transaction.where(id: ids).update_all(merchant_id: merchant_id, updated_at: now)
          enrichments_of(ids).update_all([
            "value = CAST(? AS jsonb), updated_at = ?, metadata = metadata || CAST(? AS jsonb)",
            merchant_id.to_json, now, { undone: true, superseded: true }.to_json
          ])
        end

        # The lock of the merchant that is back stays
        Transaction.where(id: locked_automatically).where.not(Transaction.automatic_merchant_lock_sql)
          .update_all("locked_attributes = locked_attributes - 'merchant_id'")
        lock_for_user!(transaction_ids, now) if lock
        Entry.where(entryable_type: "Transaction", entryable_id: transaction_ids).touch_all
      end

      def lock_for_user!(transaction_ids, now)
        Transaction.where(id: transaction_ids)
          .update_all([ "locked_attributes = locked_attributes || CAST(? AS jsonb)", { merchant_id: now }.to_json ])
        Transaction.end_automatic_merchant_claims!(transaction_ids)
      end

      def enrichments_of(transaction_ids)
        DataEnrichment.where(enrichable_type: "Transaction", enrichable_id: transaction_ids, attribute_name: "merchant_id", source: SOURCE)
      end
  end

  def initialize(transaction, enrichment)
    @transaction = transaction
    @enrichment = enrichment
  end

  def current?
    enrichment.value == transaction.merchant_id && !undone? && metadata["superseded"] != true
  end

  def undone?
    metadata["undone"] == true
  end

  # The transaction still has the merchant that undoing gave back.
  def undone_to_current_merchant?
    undone? && transaction.merchant_id.present? && enrichment.value == transaction.merchant_id
  end

  # The merchant that was assigned last, by the match or by a rule since, was
  # deleted. That leaves its record as it was, unlike clearing the merchant.
  def orphaned?
    return false if undone? || transaction.merchant_id.present?

    last = transaction.data_enrichments.where(attribute_name: "merchant_id").order(updated_at: :desc).first
    last.metadata&.dig("superseded") != true && !Merchant.exists?(last.value)
  end

  def match_kind = metadata["match_kind"]
  def name = metadata["name"]
  def matched_on = metadata["matched_on"]
  def alias_id = metadata["alias_id"]

  # Only given for a known spelling of a brand
  def origin = metadata["origin"]
  def confidence = metadata["confidence"]

  def original_merchant_id = metadata["original_merchant_id"]
  def original_merchant_name = metadata["original_merchant_name"]

  # The merchant of a remembered merge whose name the user's rule matched
  def via_merchant_id = metadata["via_merchant_id"]
  def via_merchant_name = metadata["via_merchant_name"]

  # For this one transaction the user has decided, so nothing automatic may
  # change its merchant anymore.
  #
  # @return [Boolean] false when the merchant is not the matched one anymore
  def undo!
    changed = self.class.undo!(transaction.entry.account.family, Transaction.where(id: transaction.id), lock: true)
    transaction.reload
    changed.positive?
  end

  # Says that the lock on the merchant is not the user's, so that undoing ends it.
  def record_automatic_lock!
    enrichment.update!(metadata: metadata.merge("locked_automatically" => true))
  end

  # There is nothing left to undo.
  #
  # @return [nil]
  def forget!
    enrichment.destroy!
    nil
  end

  private
    attr_reader :transaction, :enrichment

    def metadata
      enrichment.metadata || {}
    end
end
