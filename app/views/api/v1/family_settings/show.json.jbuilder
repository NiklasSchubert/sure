# frozen_string_literal: true

json.id @family.id
json.name @family.name
json.currency @family.currency
json.locale @family.locale
json.date_format @family.date_format
json.country @family.country
json.timezone @family.timezone
json.month_start_day @family.month_start_day
json.moniker @family.moniker
json.default_account_sharing @family.default_account_sharing
json.custom_enabled_currencies @family.custom_enabled_currencies?
json.enabled_currencies @family.enabled_currency_codes
json.personal_budgets @family.personal_budgets
json.household_budget_enabled @family.household_budget_enabled
json.investment_contributions_as_spending @family.investment_contributions_as_spending
json.manual_reconciliation @family.manual_reconciliation
json.auto_generate_transaction_names @family.auto_generate_transaction_names
json.role Current.user.role
json.changeable_fields @family.settings_changeable_by(Current.user)
json.created_at @family.created_at.iso8601
json.updated_at @family.updated_at.iso8601
