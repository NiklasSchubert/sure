# frozen_string_literal: true

json.data do
  json.partial! "api/v1/import_setup_mappings/mapping", mapping: @mapping
end
