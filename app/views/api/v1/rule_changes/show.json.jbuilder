# frozen_string_literal: true

json.data do
  json.partial! "api/v1/rules/rule", rule: @rule
end
json.notification_baseline_timed_out @notification_baseline_timed_out
