# frozen_string_literal: true

json.provider_available @provider_available

json.securities @options do |option|
  json.id option.id
  json.ticker option.symbol
  json.name option.name
  json.exchange_name option.exchange_name
  json.currency option.currency
  json.isin option.isin
  json.price_provider option.price_provider
end
