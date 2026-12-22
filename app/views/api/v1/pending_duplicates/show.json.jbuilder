# frozen_string_literal: true

json.transaction do
  json.partial! "api/v1/transfers/transaction_side", transaction: @transaction
end
# Merging deletes this transfer with its fee transactions
json.in_transfer @transaction.transfer.present?

json.can_merge @can_merge
json.can_dismiss @can_dismiss

if @suggested_entry
  json.suggestion do
    json.partial! "api/v1/transfers/transaction_side", transaction: @suggested_entry.transaction
  end
else
  json.suggestion nil
end

json.candidates @candidate_entries do |entry|
  json.partial! "api/v1/transfers/transaction_side", transaction: entry.transaction
end

json.pagination do
  json.page @pagy.page
  json.per_page @per_page
  json.total_count @pagy.count
  json.total_pages @pagy.pages
end
