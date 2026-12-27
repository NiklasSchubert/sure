# Which bank connections of the household a user sees beside their accounts.
class ProviderConnectionVisibility
  def initialize(user, accessible_account_ids: user.accessible_accounts.pluck(:id))
    @user = user
    @accessible_account_ids = accessible_account_ids
  end

  def visible?(item)
    return true if @user.admin?

    account_ids = item.respond_to?(:accounts) ? item.accounts.map(&:id) : []

    # Ownership shows a member their own connection, importantly including
    # one just created that has not synced any accounts yet. It must not
    # widen what they can see, so an owner is shown the card only while
    # every account on it is already accessible to them.
    is_own = item.respond_to?(:owned_by?) && item.owned_by?(@user)
    return true if is_own && (account_ids - @accessible_account_ids).empty?

    (account_ids & @accessible_account_ids).any?
  end
end
