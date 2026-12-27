# frozen_string_literal: true

json.data do
  json.currency @statement.statement_currency
  json.checks @checks do |check|
    json.key check[:key]
    json.matched check[:status] == "matched"
    json.statement_amount check[:statement_amount].to_s
    json.ledger_amount check[:ledger_amount].to_s
    json.difference check[:difference].to_s
  end
end
