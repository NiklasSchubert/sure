# frozen_string_literal: true

json.recurring_occurrences @occurrences do |recurring_occurrence|
  json.partial! "recurring_occurrence", recurring_occurrence: recurring_occurrence
end

json.pagination do
  json.page @pagy.page
  json.per_page @per_page
  json.total_count @pagy.count
  json.total_pages @pagy.pages
end
