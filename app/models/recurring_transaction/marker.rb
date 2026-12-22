class RecurringTransaction
  # Makes a manual series out of a transaction, unless one already stands for it.
  class Marker
    # The message is localized and fit to show to the user.
    class AlreadyRecurringError < StandardError; end

    attr_reader :transaction, :user

    def initialize(transaction, user:)
      @transaction = transaction
      @user = user
    end

    # Why the transaction cannot be marked, or nil when it can.
    def blocked_message
      if series_covering_entry
        I18n.t("recurring_transactions.already_covered")
      elsif RecurringTransaction.identity_taken_by(transaction)
        I18n.t("recurring_transactions.already_exists")
      end
    end

    # The check and the create hold the entry lock the Allocator and the
    # add-bill form take, so neither can slip in between them.
    #
    # @raise [AlreadyRecurringError] when a series already stands for the transaction
    # @raise [ActiveRecord::RecordNotUnique] when a concurrent request created
    #   the same series for another transaction
    def mark!
      Entry.transaction do
        Allocator.lock_entry!(entry)
        blocked = blocked_message
        raise AlreadyRecurringError, blocked if blocked

        RecurringTransaction.create_from_transaction(transaction)
      end
    end

    private

      def entry
        transaction.entry
      end

      def series_covering_entry
        user.family.recurring_transactions.accessible_by(user).covering(entry)
      end
  end
end
