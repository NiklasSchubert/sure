# frozen_string_literal: true

json.id merchant_alias.id
json.match_kind merchant_alias.match_kind
json.name merchant_alias.name
json.origin merchant_alias.origin
json.merchant do
  json.id merchant_alias.merchant.id
  json.name merchant_alias.merchant.name
  json.logo_url api_merchant_logo_url(merchant_alias.merchant)
end
json.created_at merchant_alias.created_at.iso8601
json.updated_at merchant_alias.updated_at.iso8601
