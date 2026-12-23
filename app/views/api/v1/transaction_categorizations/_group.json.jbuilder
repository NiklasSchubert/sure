# frozen_string_literal: true

json.name group.display_name
# The text a rule for this group looks for in transaction names
json.grouping_key group.grouping_key
json.transaction_type group.transaction_type
json.transactions_count group.entries.size

json.totals group.entries.group_by(&:currency).sort.to_a do |currency, entries|
  total = Money.new(entries.sum(&:amount).abs, currency)
  json.currency currency
  json.amount total.format
  json.amount_cents money_to_minor_units(total)
end

json.transactions group.entries.first(Api::V1::TransactionCategorizationsController::MAX_TRANSACTIONS) do |entry|
  json.partial! "api/v1/transfers/transaction_side", transaction: entry.transaction
end
