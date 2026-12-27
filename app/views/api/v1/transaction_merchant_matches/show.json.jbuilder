# frozen_string_literal: true

json.can_undo @can_undo
if @merchant_match
  json.merchant_match do
    json.match_kind @merchant_match.match_kind
    json.name @merchant_match.name
    json.matched_on @merchant_match.matched_on
    json.original_merchant_name @merchant_match.original_merchant_name
    json.via_merchant_name @merchant_match.via_merchant_name
    json.origin @merchant_match.origin
    json.confidence @merchant_match.confidence
  end
else
  json.merchant_match nil
end
if @merchant_suggestion
  json.merchant_suggestion do
    json.partial! "api/v1/merchant_suggestions/merchant_suggestion", merchant_suggestion: @merchant_suggestion
  end
else
  json.merchant_suggestion nil
end
