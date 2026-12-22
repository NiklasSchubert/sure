class Transaction
  # Merges a pending transaction into the posted one the user picked for it.
  class PendingDuplicateMerger
    attr_reader :transaction

    def initialize(transaction)
      @transaction = transaction
    end

    # Stores the pick as the merge suggestion, which stays when the merge is
    # refused. Returns whether the transactions were merged.
    def merge_with(posted_entry)
      transaction.update!(
        extra: (transaction.extra || {}).merge(
          "potential_posted_match" => {
            "entry_id" => posted_entry.id,
            "reason" => "manual_match",
            "posted_amount" => posted_entry.amount.to_s,
            "confidence" => "high",  # Manual matches are high confidence
            "detected_at" => Date.current.to_s
          }
        )
      )

      transaction.merge_with_duplicate!
    end
  end
end
