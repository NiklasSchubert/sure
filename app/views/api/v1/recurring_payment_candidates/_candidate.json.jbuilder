# frozen_string_literal: true

json.partial! "api/v1/recurring_payments/linkable_transaction", entry: entry
json.match_reasons match_reasons(signals)

if remaining
  money = Money.new(remaining, entry.currency)
  json.remaining_amount money.format
  json.remaining_amount_cents (money.amount * money.currency.minor_unit_conversion).round(0).to_i
else
  json.remaining_amount nil
  json.remaining_amount_cents nil
end
