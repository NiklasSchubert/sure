# frozen_string_literal: true

json.can_change @can_change
json.total_count @total_count
json.merchant_suggestions @merchant_suggestions, partial: "api/v1/merchant_suggestions/merchant_suggestion", as: :merchant_suggestion
