# Removes a transfer. Its two transactions stay and count on their own again;
# its fees are deleted.
class Transfer::Unlinker
  def initialize(transfer, user:)
    @transfer = transfer
    @user = user
  end

  # Unlinking needs write access to one endpoint, plus every account holding a
  # fee transaction, since destroying the transfer deletes those fees. Returns
  # the account to run the permission check against: the first one the user
  # cannot write to, or a writable endpoint.
  def permission_account
    endpoints = [ transfer.from_account, transfer.to_account ].compact
    fee_accounts = Account.where(id: transfer.fee_transactions.joins(:entry).select("entries.account_id")).to_a
    writable_ids = user.family.accounts.writable_by(user)
                     .where(id: (endpoints + fee_accounts).map(&:id))
                     .pluck(:id).to_set

    writable_endpoint = endpoints.find { |account| writable_ids.include?(account.id) }
    return endpoints.first unless writable_endpoint

    fee_accounts.find { |account| !writable_ids.include?(account.id) } || writable_endpoint
  end

  # A link the Wise sync makes again on its own is rejected instead, so it
  # stays removed.
  def unlink!
    return reject! if WiseItem::InterbalanceLinker.relinks?(transfer)

    recalculating_fee_accounts { transfer.destroy! }
  end

  # Neither the automatic matcher nor the hint suggests the pair again.
  def reject!
    recalculating_fee_accounts { transfer.reject! }
  end

  private
    attr_reader :transfer, :user

    # The deleted fees no longer lower the balances of their accounts. A sync
    # that ran before the commit would still count them.
    def recalculating_fee_accounts
      fee_entries = transfer.fee_transactions.includes(entry: :account).map(&:entry)
      yield
      ActiveRecord.after_all_transactions_commit { Transfer.recalculate_balances(fee_entries) }
    end
end
