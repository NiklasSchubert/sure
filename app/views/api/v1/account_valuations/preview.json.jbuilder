# frozen_string_literal: true

json.date @date
json.currency @account.currency
json.new_balance @amount.to_s("F")
json.old_balance @result.old_balance&.to_s("F")

if @account.investment?
  cash_balance = @result.new_cash_balance || BigDecimal("0")
  json.cash_balance cash_balance.to_s("F")
  json.holdings_value (@result.new_balance - cash_balance).to_s("F")
else
  json.cash_balance nil
  json.holdings_value nil
end

if @replaced_entry
  json.replaces do
    json.id @replaced_entry.id
    json.amount @replaced_entry.amount_in_database.to_s("F")
    json.kind @replaced_entry.entryable.kind
  end
else
  json.replaces nil
end
