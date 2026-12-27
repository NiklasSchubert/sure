# frozen_string_literal: true

json.enabled @enabled
json.can_switch @can_switch

json.transfers @transfers do |transfer|
  json.id transfer.id
  json.can_answer pending_review.answerable?(transfer)
  json.outflow_transaction do
    json.partial! "api/v1/transfers/transaction_side", transaction: transfer.outflow_transaction
  end
  json.inflow_transaction do
    json.partial! "api/v1/transfers/transaction_side", transaction: transfer.inflow_transaction
  end
end

json.pagination do
  json.page @pagy.page
  json.per_page @per_page
  json.total_count @pagy.count
  json.total_pages @pagy.pages
end
