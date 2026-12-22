# frozen_string_literal: true

series = recurring_occurrence.recurring_transaction
money_to_minor_units = ->(money) { (money.amount * money.currency.minor_unit_conversion).round(0).to_i }

json.id recurring_occurrence.id
json.recurring_transaction_id series.id
json.name series.display_name
json.bill_type series.bill_type
json.due_on recurring_occurrence.due_on
json.effective_due_on recurring_occurrence.effective_due_on
json.snoozed_until recurring_occurrence.snoozed_until
json.status recurring_occurrence.status
json.state occurrence_state(recurring_occurrence)
json.currency recurring_occurrence.currency
json.minor_unit_conversion Money::Currency.new(recurring_occurrence.currency).minor_unit_conversion
{
  expected_amount: recurring_occurrence.resolved_expected_amount_money,
  paid_amount: recurring_occurrence.confirmed_allocated_money,
  remaining_amount: recurring_occurrence.remaining_amount_money
}.each do |key, money|
  json.set! key, money.format
  json.set! "#{key}_cents", money_to_minor_units.call(money)
end
json.amount_overridden recurring_occurrence.expected_amount.present?
json.autopay series.autopay
json.payment_url series.payment_url
json.can_change can_change?(series)

if series.account.present?
  json.account do
    json.id series.account.id
    json.name series.account.name
    json.account_type series.account.accountable_type&.underscore
  end
else
  json.account nil
end

if series.merchant.present?
  json.merchant do
    json.id series.merchant.id
    json.name series.merchant.name
  end
else
  json.merchant nil
end

payments = visible_payments(recurring_occurrence).sort_by { |payment| [ payment.paid_on, payment.created_at ] }
json.payments payments do |payment|
  json.partial! "api/v1/recurring_payments/recurring_payment", payment: payment
end
