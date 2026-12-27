# frozen_string_literal: true

entry = match.entry
json.id match.id
json.date entry.date
json.name entry.name
json.amount entry.amount_money.format
json.amount_decimal entry.amount.to_s("F")
json.currency entry.currency
json.account_name entry.account.name
json.category_name match.category&.name
json.merchant_name match.merchant&.name
