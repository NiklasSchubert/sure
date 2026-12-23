# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/exchange_rates_controller_test.rb.
RSpec.describe 'API V1 Exchange Rate', type: :request do
  let(:family) do
    Family.create!(
      name: 'API Family',
      currency: 'USD',
      locale: 'en',
      date_format: '%m-%d-%Y'
    )
  end

  let(:user) do
    family.users.create!(
      email: 'api-transfer-user@example.com',
      password: 'password123',
      password_confirmation: 'password123'
    )
  end

  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.create!(
      user: user,
      name: 'API Docs Key',
      key: key,
      scopes: %w[read_write],
      source: 'web'
    )
  end

  let(:read_only_api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.create!(
      user: user,
      name: 'Read-only Docs Key',
      key: key,
      scopes: %w[read],
      source: 'mobile'
    )
  end

  let(:'X-Api-Key') { api_key.plain_key }

  path '/api/v1/exchange_rate' do
    get 'Find the rate between two currencies' do
      tags 'Exchange Rates'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'
      description 'The rate a transfer without a rate of its own would use on that day.'
      parameter name: :from, in: :query, type: :string, required: true, description: 'Currency code'
      parameter name: :to, in: :query, type: :string, required: true, description: 'Currency code'
      parameter name: :date, in: :query, required: false, schema: { type: :string, format: :date }, description: 'Defaults to today'

      let(:from) { 'EUR' }
      let(:to) { 'USD' }
      let(:date) { '2026-01-15' }

      before { ExchangeRate.create!(from_currency: 'EUR', to_currency: 'USD', date: date, rate: 1.1623) if from == 'EUR' }

      response '200', 'rate found' do
        schema '$ref' => '#/components/schemas/CurrencyExchangeRate'

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '404', 'no rate known' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        before { allow(ExchangeRate).to receive(:find_or_fetch_rate).and_return(nil) }

        run_test!
      end

      response '422', 'unknown currency' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:from) { 'nope' }

        run_test!
      end
    end
  end
end
