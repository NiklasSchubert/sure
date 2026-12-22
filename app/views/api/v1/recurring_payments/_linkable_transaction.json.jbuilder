# frozen_string_literal: true

money = entry.amount_money

json.id entry.entryable_id
json.name entry.name
json.date entry.date
json.amount money.format
json.amount_cents (money.amount * money.currency.minor_unit_conversion).round(0).to_i
json.currency entry.currency
json.minor_unit_conversion money.currency.minor_unit_conversion
json.account do
  json.id entry.account.id
  json.name entry.account.name
  json.account_type entry.account.accountable_type&.underscore
end
