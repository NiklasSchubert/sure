# frozen_string_literal: true

json.matching_count @existing_transactions.matching.count
json.matched_count @existing_transactions.matched.count
json.transactions @existing_transactions.preview do |transaction|
  json.partial! "api/v1/transfers/transaction_side", transaction: transaction
  json.merchant_name transaction.merchant&.name
end
