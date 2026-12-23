# frozen_string_literal: true

json.budget_categories @budget_categories do |budget_category|
  json.partial! "api/v1/budget_categories/budget_category", budget_category: budget_category
end
