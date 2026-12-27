# frozen_string_literal: true

json.array! choices || [] do |label, value|
  json.value value
  json.label label
end
