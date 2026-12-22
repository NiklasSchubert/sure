# frozen_string_literal: true

json.recurring_suggestions @recurring_suggestions do |recurring_suggestion|
  json.partial! "recurring_suggestion", recurring_suggestion: recurring_suggestion
end

json.pagination do
  json.page @pagy.page
  json.per_page @per_page
  json.total_count @pagy.count
  json.total_pages @pagy.pages
end
