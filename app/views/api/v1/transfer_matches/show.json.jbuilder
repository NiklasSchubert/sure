# frozen_string_literal: true

json.candidates @candidates do |candidate|
  json.transaction do
    json.partial! "api/v1/transfers/transaction_side", transaction: candidate[:transaction]
  end
  json.days_apart candidate[:days_apart]
  json.previously_rejected candidate[:previously_rejected]
end

# Accounts a new counterpart can be booked in instead
json.accounts @accounts do |account|
  json.id account.id
  json.name account.name
  json.account_type account.accountable_type.underscore
  json.currency account.currency
end
