# frozen_string_literal: true

json.data do
  json.array! @rows, partial: "api/v1/import_setup_rows/row", as: :row
end

json.meta do
  json.page @pagy.page
  json.per_page @per_page
  json.total_count @pagy.count
  json.total_pages @pagy.pages
end
