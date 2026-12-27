# frozen_string_literal: true

json.data do
  json.partial! "api/v1/rule_applications/preview"
  json.active_rules_above_count @active_rules_above_count
  json.partial! "api/v1/rule_applications/estimate", estimate: @estimate
end
