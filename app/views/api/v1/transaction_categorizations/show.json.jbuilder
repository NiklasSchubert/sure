# frozen_string_literal: true

json.uncategorized_count @uncategorized_count
json.recent_category_ids @recent_category_ids
json.can_create_rules @can_create_rules
json.has_more @has_more

json.groups @groups do |group|
  json.partial! "api/v1/transaction_categorizations/group", group: group
end
