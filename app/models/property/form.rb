# Sets up and changes properties entered by hand. A new one stays a draft
# until it has a value.
class Property::Form
  Error = Class.new(StandardError)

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

  # Gives a draft its purchase value and makes it an active account.
  #
  # @raise [Error]
  def finish_setup!(balance:, currency: nil, purchase_date: nil)
    Account.transaction do
      purchase_value = Property::PurchaseValue.new(account, date: purchase_date)
      result = save_value(balance: balance, currency: currency, purchase_value: purchase_value)
      raise Error, result.error unless result.success?

      account.activate!
    end
  end

  # Changes the details and, with a +balance+, the market value of a property
  # that is set up. A new currency records the value again in it.
  #
  # @raise [ActiveRecord::RecordInvalid, Error]
  def update!(attributes, balance: nil)
    Account.transaction do
      previous_currency = account.currency
      account.update!(attributes)
      account.accountable.lock_saved_attributes!
      value = balance || account.balance
      currency_changed = account.active? && account.currency != previous_currency
      next if value == account.balance && !currency_changed

      result = save_value(balance: value)
      raise Error, result.error unless result.success?
    end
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
