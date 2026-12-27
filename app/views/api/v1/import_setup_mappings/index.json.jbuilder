# frozen_string_literal: true

json.data do
  json.array! @mappings, partial: "api/v1/import_setup_mappings/mapping", as: :mapping
end

json.meta do
  json.page @pagy.page
  json.per_page @per_page
  json.total_count @pagy.count
  json.total_pages @pagy.pages
  json.creates_records @step.creates_records?
  json.options @step.options do |option|
    json.id option.id
    json.name option.name
    json.parent_name option.parent_name
  end
end
