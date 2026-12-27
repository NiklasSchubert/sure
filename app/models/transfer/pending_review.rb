# The automatic matches waiting for this user's answer.
class Transfer::PendingReview
  ANSWERS = %w[confirmed rejected].freeze

  def initialize(user)
    @user = user
  end

  # Matches with both sides in accounts the user can see.
  def transfers
    Transfer.pending
      .where(inflow_transaction_id: accessible_transaction_ids)
      .where(outflow_transaction_id: accessible_transaction_ids)
  end

  # Either answer writes to both sides, so a read-only share is not enough.
  def answerable?(transfer)
    writable_account_ids.include?(transfer.from_account&.id) &&
      writable_account_ids.include?(transfer.to_account&.id)
  end

  # Leaves out what the user may not answer or someone answered meanwhile.
  #
  # @return [Integer] how many matches were answered
  def answer!(transfer_ids, status)
    selected = transfers
      .where(id: transfer_ids)
      .includes(inflow_transaction: { entry: :account }, outflow_transaction: { entry: :account })

    selected.count { |transfer| answerable?(transfer) && answer_once!(transfer, status) }
  end

  private

    attr_reader :user

    # Reloads under a row lock, so a match a concurrent request already
    # confirmed or rejected is skipped instead of being resolved twice.
    def answer_once!(transfer, status)
      transfer.with_lock do
        next false unless transfer.pending?

        status == "confirmed" ? transfer.confirm! : transfer.reject!
        true
      end
    rescue ActiveRecord::RecordNotFound
      # Already rejected (destroyed) by a concurrent action
      false
    end

    def accessible_transaction_ids
      user.family.transactions
        .joins(entry: :account)
        .merge(Account.accessible_by(user))
        .select(:id)
    end

    def writable_account_ids
      @writable_account_ids ||= Account.writable_by(user).where(family: user.family).ids.to_set
    end
end
