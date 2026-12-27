# frozen_string_literal: true

json.data do
  json.id @import.id
  json.type @import.type
  json.status @import.status
  json.changeable @import.awaiting_choices? && import_policy.update?
  json.account @import.account&.slice(:id, :name) if @import.account.nil? || @import.account.shared_with?(current_resource_owner)

  json.file do
    json.col_sep @import.col_sep
    json.rows_to_skip @import.rows_to_skip
    json.rows_count @setup.file_rows_count
    json.max_rows_count @import.max_row_count
    json.columns @setup.file_columns do |column|
      json.name column.name
      json.samples column.samples
      json.date_formats column.date_formats
      json.distinct_values column.distinct_values
    end
  end

  json.columns @setup.column_fields do |field|
    json.name field.name
    json.required field.required
  end
  json.formats @setup.formats
  json.date_formats @setup.date_formats do |label, format|
    json.format format
    json.label label
  end
  json.number_formats Import::NUMBER_FORMATS.keys
  json.configuration @setup.configuration
  json.template @setup.template ? { created_at: @setup.template.created_at.iso8601 } : nil

  json.row_fields @setup.row_fields
  json.rows_count @import.rows_count
  json.invalid_rows_count @setup.invalid_rows.size
  json.mapping_steps @setup.mapping_steps(current_resource_owner) do |step|
    json.name step.name
    json.values_count step.mappings.size
    json.open_values_count step.mappings.count { |mapping| step.open?(mapping) }
  end
end
