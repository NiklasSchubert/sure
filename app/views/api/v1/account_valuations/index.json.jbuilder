# frozen_string_literal: true

json.account do
  json.id @account.id
  json.balance @account.balance.to_s("F")
  json.currency @account.currency
  json.can_edit @writable
  # The web offers a new balance only where no provider reports it
  json.can_add @writable && !@account.linked?
end

json.valuations @entries do |entry|
  json.id entry.id
  json.date entry.date
  json.amount entry.amount.to_s("F")
  json.currency entry.currency
  json.kind entry.entryable.kind
  json.notes entry.notes
end

json.pagination do
  json.page @pagy.page
  json.per_page @per_page
  json.total_count @pagy.count
  json.total_pages @pagy.pages
end
