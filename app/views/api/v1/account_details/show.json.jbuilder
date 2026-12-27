# frozen_string_literal: true

user = Current.user
policy = AccountPolicy.new(user, @account)
is_linked = @account.linked?
is_writable = policy.update?

json.partial! "api/v1/accounts/account", account: @account
json.balance_decimal api_plain_decimal(@account.balance)
json.notes @account.notes
json.linked is_linked
json.provider_name @account.provider_name
json.enable_category_matcher(@account.supports_category_matcher? ? @account.enable_category_matcher : nil)
json.cost_basis_method(@account.supports_trades? ? @account.cost_basis_method : nil)
json.is_default user.default_account_id == @account.id
json.permission @account.permission_for(user)
json.logo do
  json.url api_account_logo_url(@account)
  json.removable @account.logo.attached?
end
json.abilities do
  json.edit is_writable
  json.delete policy.destroy? && !is_linked
  json.unlink is_writable && is_linked && user.admin?
  json.set_default @account.eligible_for_transaction_default?
  json.reconcile is_writable && !is_linked && @account.family.manual_reconciliation? && @account.transactions.exists?
end
json.type_details api_type_details(@account)
json.card_settings(@account.credit_card? ? api_card_settings(@account) : nil)
json.warning @warning
