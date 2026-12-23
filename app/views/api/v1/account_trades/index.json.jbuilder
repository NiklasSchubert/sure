# frozen_string_literal: true

json.account do
  json.id @account.id
  json.currency @account.currency
  json.can_edit @writable
  # The web offers new trades in investment accounts only
  json.can_add @writable && @account.investment?
end

# What the web offers for dividends and interest
json.securities @securities do |security|
  json.id security.id
  json.ticker security.ticker
  json.name security.name
end

json.trades @entries do |entry|
  json.partial! "trade", entry: entry
end

json.pagination do
  json.page @pagy.page
  json.per_page @per_page
  json.total_count @pagy.count
  json.total_pages @pagy.pages
end
