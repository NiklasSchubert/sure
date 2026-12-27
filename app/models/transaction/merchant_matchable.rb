# Merchants that were assigned because of a name the family keeps
# (Merchant::NameResolver), with the reason and a way back.
module Transaction::MerchantMatchable
  extend ActiveSupport::Concern

  AUTOMATIC_MERCHANT_SOURCES = %w[merchant_alias ai similar rule].freeze

  included do
    # For preloading; stale once the merchant changes, unlike #merchant_match
    has_one :merchant_match_enrichment,
      -> { where(source: Transaction::MerchantMatch::SOURCE, attribute_name: "merchant_id") },
      class_name: "DataEnrichment", as: :enrichable

    after_save :end_automatic_merchant_claims, if: :saved_change_to_merchant_id?

    # No lock on the merchant, or only one that the AI, the copying from similar
    # transactions or a match set itself, while the merchant is still theirs.
    scope :without_user_merchant_lock, -> {
      where("transactions.locked_attributes ->> 'merchant_id' IS NULL").or(where(automatic_merchant_lock_sql))
    }
  end

  class_methods do
    def automatic_merchant_lock_sql
      [
        enriched_from_sql("merchant_id", "ai"),
        enriched_from_sql("merchant_id", "similar", metadata: { locked_by_similar: true }),
        enriched_from_sql("merchant_id", Transaction::MerchantMatch::SOURCE, metadata: { locked_automatically: true })
      ].join(" OR ")
    end

    # Transactions of these merchants, and those reported under them that were
    # matched to another one. Never NULL, so that it can be negated.
    def reported_under_sql(merchant_ids)
      ids = Array(merchant_ids).compact_blank
      matches = ids.product(%w[original_merchant_id via_merchant_id]).map do |id, key|
        enriched_from_sql("merchant_id", Transaction::MerchantMatch::SOURCE, metadata: { key => id })
      end
      "(#{[ sanitize_sql_array([ "COALESCE(transactions.merchant_id IN (?), FALSE)", ids ]), *matches ].join(" OR ")})"
    end

    # Ends the claims of automatic sources on these transactions' merchant, so
    # that it counts as set by someone else, even where it is the same again.
    def end_automatic_merchant_claims!(transaction_ids)
      DataEnrichment.where(enrichable_type: name, enrichable_id: transaction_ids, attribute_name: "merchant_id", source: AUTOMATIC_MERCHANT_SOURCES)
        .update_all(Arel.sql(%(metadata = COALESCE(metadata, '{}'::jsonb) || '{"superseded": true}'::jsonb)))
    end
  end

  # nil when no name ever decided the merchant of this transaction
  def merchant_match
    enrichment = data_enrichments.find_by(source: Transaction::MerchantMatch::SOURCE, attribute_name: "merchant_id")
    Transaction::MerchantMatch.new(self, enrichment) if enrichment
  end

  # Like #merchant_match, but only while the match counts, and from the preload.
  def current_merchant_match
    match = Transaction::MerchantMatch.new(self, merchant_match_enrichment) if merchant_match_enrichment
    match if match&.current?
  end

  # The merchant and, before it, those it was reported under before a match: what
  # bills know the payment by.
  def reported_merchant_ids
    return [] if merchant_id.nil?

    match = current_merchant_match
    [ match&.original_merchant_id, match&.via_merchant_id, merchant_id ].compact.uniq
  end

  def reported_under?(id)
    id.present? && (merchant_id == id || reported_merchant_ids.include?(id))
  end

  # Gives the transaction the merchant that a bank or the AI found, or the one its
  # name stands for in the family.
  #
  # Reporting the same merchant again changes nothing: what became of it since,
  # by a match, by undoing it or by a rule, stays.
  #
  # @param found [Merchant, nil]
  # @param transaction_name decides when no merchant was found; nil for transactions
  #   that were there before, which only the preview may change
  # @return [Boolean] whether the merchant changed
  def assign_found_merchant(found, source:, resolver:, transaction_name: nil, metadata: {})
    return false if locked?(:merchant_id)

    is_settled = found ? found.id == merchant_id : (merchant_id.present? || transfer? || transaction_name.nil?)
    return false if is_settled
    return enrich_found_merchant(found, source: source, metadata: metadata) if merchant_id.nil? && resolver.none?

    match = merchant_match
    match = match.forget! if match&.orphaned?
    return false if match && match.original_merchant_id == found&.id

    decision = resolver.resolve(merchant_name: found&.name, transaction_name: transaction_name) unless match&.undone?
    if decision && decision.merchant_id != found&.id
      return false if merchant_set_by_rule?

      return assign_matched_merchant(decision, original_name: found&.name, original: found)
    end

    match.forget! if found && match && !match.undone?
    enrich_found_merchant(found, source: source, metadata: metadata)
  end

  # @param original [Merchant, nil] what undoing goes back to
  # @return [Boolean] whether the merchant changed
  def assign_matched_merchant(decision, original_name:, original: nil)
    return false if merchant_match&.undone?

    metadata = decision.reason.merge("original_merchant_id" => original&.id, "original_merchant_name" => original_name)
    enrich_attribute(:merchant_id, decision.merchant_id, source: Transaction::MerchantMatch::SOURCE, metadata: metadata)
  end

  private
    def enrich_found_merchant(found, source:, metadata:)
      return false if found.nil?

      enrich_attribute(:merchant_id, found.id, source: source, metadata: metadata)
    end

    def merchant_set_by_rule?
      return false if merchant_id.nil?

      data_enrichments.where(source: "rule", attribute_name: "merchant_id").any? { |enrichment| enrichment.value == merchant_id }
    end

    # An automatic source rewrites its record right after the save
    # (Enrichable#log_enrichment), so it does not end its own claim.
    def end_automatic_merchant_claims
      self.class.end_automatic_merchant_claims!(id)
    end
end
