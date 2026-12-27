# frozen_string_literal: true

json.data do
  json.rules_count @rules.size
  json.match_count @match_count
  json.partial! "api/v1/rule_applications/estimate", estimate: @estimate
end
