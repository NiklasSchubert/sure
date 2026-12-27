# frozen_string_literal: true

json.can_change @can_change
json.auto_merge @auto_merge
json.merchant_aliases @merchant_aliases, partial: "api/v1/merchant_aliases/merchant_alias", as: :merchant_alias
