# frozen_string_literal: true

json.data do
  json.id @import.id
  json.status @import.status
  json.error @import.failed? ? @import.error : nil
  json.created_at @import.created_at.iso8601
  json.transactions_count @import.rows_count
  json.publishable @publishable
  json.data_committed @data_committed

  if @preview
    json.preview do
      json.start_date @preview.period.first
      json.end_date @preview.period.last
      json.totals @preview.totals do |total|
        json.income total.income.as_json
        json.expenses total.expenses.as_json
      end
      json.accounts @preview.accounts
      json.updated_transactions_count @preview.updated_transactions_count
      json.doubled_transactions_count @preview.doubled_transactions_count
      json.new_categories @preview.new_categories
      json.new_tags @preview.new_tags
      json.sample_transactions @preview.sample_rows do |row|
        json.date row.date
        json.name row.name
        json.amount row.money.abs.as_json
        json.income row.money.negative?
        json.account_name row.account_name
        json.category_name row.category_name
      end
    end
  else
    json.preview nil
  end

  if @imported_entries
    json.result do
      json.new_transactions_count @imported_entries.count
      json.start_date @imported_entries.minimum(:date)&.iso8601
      json.account_ids @imported_entries.where(account_id: current_resource_owner.accessible_accounts.select(:id)).distinct.pluck(:account_id)
    end
  else
    json.result nil
  end
end
