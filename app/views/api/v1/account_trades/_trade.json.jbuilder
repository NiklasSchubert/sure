# frozen_string_literal: true

trade = entry.trade

json.id trade.id
json.date entry.date
json.name entry.name
json.amount entry.amount.to_s("F")
json.currency entry.currency
json.qty trade.qty.to_s("F")
json.price trade.price.to_s("F")
json.fee trade.fee.to_s("F")
json.price_currency trade.currency
json.investment_activity_label trade.investment_activity_label
json.notes entry.notes
json.excluded entry.excluded
json.linked entry.linked?

if trade.security.cash?
  json.security nil
else
  json.security do
    json.id trade.security.id
    json.ticker trade.security.ticker
    json.name trade.security.name
  end
end
