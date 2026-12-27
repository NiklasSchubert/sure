# frozen_string_literal: true

row.validate
json.id row.id
json.row_number row.source_row_number
json.values row.import.column_keys.index_with { |name| row[name].to_s }
json.invalid_fields row.errors.attribute_names
has_extra_values = row.errors.any? && @setup.misread?(row)
json.extra_values has_extra_values
json.errors row.errors.full_messages + (has_extra_values ? [ "The row has more values than the file has columns" ] : [])
