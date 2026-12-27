# frozen_string_literal: true

target = @step.target_of(mapping)

json.id mapping.id
json.value mapping.key.to_s
json.rows_count @step.rows_count_of(mapping)
json.create mapping.creatable? || false
json.target target ? { id: target.id, name: target.name } : nil
json.open @step.open?(mapping)
