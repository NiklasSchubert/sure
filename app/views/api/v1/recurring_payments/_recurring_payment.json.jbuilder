# frozen_string_literal: true

money = payment.allocated_amount_money
entry = payment.entry
shows_transaction = entry&.transaction? && can_see?(entry)

json.id payment.id
json.state payment.state
json.paid_on payment.paid_on
json.amount money.format
json.amount_cents (money.amount * money.currency.minor_unit_conversion).round(0).to_i
json.linked entry.present?
json.match_confidence payment.match_confidence&.to_f
json.match_reasons shows_transaction ? match_reasons(payment.match_signals) : []

if shows_transaction
  json.transaction do
    json.partial! "api/v1/recurring_payments/linkable_transaction", entry: entry
  end
else
  json.transaction nil
end
