# Sets up and changes properties entered by hand. A new one stays a draft
# until it has a value.
class Property::Form
  attr_reader :account

  def initialize(account)
    @account = account
  end

  # @raise [ActiveRecord::RecordInvalid]
  def self.create_draft!(attributes, family:, owner:)
    account = family.accounts.create!(
      attributes.merge(
        balance: 0,
        status: "draft",
        owner: owner,
        currency: attributes[:currency].presence || family.currency
      )
    )
    # Details typed in by hand are user-set, so a later AVM link sends the
    # user's area rather than deferring to the provider's record.
    account.accountable.lock_saved_attributes!
    account.auto_share_with_family! if family.share_all_by_default?

    new(account)
  end

  # The first value of a draft is what it was bought for; later ones are its
  # market value today. Returns the balance manager's result.
  def save_value(balance:, currency: nil, purchase_value: Property::PurchaseValue.new(account))
    result = nil
    Account.transaction(requires_new: true) do
      account.update!(currency: currency) if currency.present?
      result = account.draft? ? purchase_value.save(balance) : account.set_current_balance(balance)
      raise ActiveRecord::Rollback unless result.success?
    end
    result
  end
end
