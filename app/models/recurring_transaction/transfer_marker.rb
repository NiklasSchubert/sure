class RecurringTransaction
  # Makes a manual series out of a transfer, unless one already stands for it.
  class TransferMarker
    AlreadyRecurringError = Class.new(StandardError)

    def initialize(transfer)
      @transfer = transfer
    end

    # @raise [AlreadyRecurringError] when a series already stands for the transfer
    # @raise [ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique] when
    #   the series cannot be saved for another reason
    def mark!
      raise AlreadyRecurringError if already_recurring?

      RecurringTransaction.create_from_transfer(@transfer)
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      # RecordNotUnique covers the race window between the series lookup and
      # `create!` (the partial unique index protects us at the DB level). When
      # the colliding series is the one we were creating, a concurrent request
      # won the insert, which is the same outcome as marking it twice.
      raise AlreadyRecurringError if already_recurring?

      raise
    end

    private

      def already_recurring?
        RecurringTransaction.transfer_series_for(@transfer).present?
      end
  end
end
