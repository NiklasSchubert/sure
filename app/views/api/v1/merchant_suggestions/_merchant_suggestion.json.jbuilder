# frozen_string_literal: true

json.brand merchant_suggestion.brand&.name
json.transactions_count merchant_suggestion.transactions_count
json.merchant do
  json.partial! "api/v1/merchant_suggestions/merchant", merchant: merchant_suggestion.merchant
end
json.target do
  json.partial! "api/v1/merchant_suggestions/merchant", merchant: merchant_suggestion.target
end
