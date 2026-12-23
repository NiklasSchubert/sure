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
    WiseItem::InterbalanceLinker.relinks?(transfer) ? transfer.reject! : transfer.destroy!
  end

  private
    attr_reader :transfer, :user
end
