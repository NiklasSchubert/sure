# frozen_string_literal: true

json.can_undo @can_undo
if @merchant_match
  json.merchant_match do
    json.match_kind @merchant_match.match_kind
    json.name @merchant_match.name
    json.matched_on @merchant_match.matched_on
    json.original_merchant_name @merchant_match.original_merchant_name
    json.via_merchant_name @merchant_match.via_merchant_name
  end
else
  json.merchant_match nil
end
