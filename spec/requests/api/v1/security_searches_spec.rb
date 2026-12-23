# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/security_searches_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Security Search', type: :request do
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
      email: 'api-security-searches-user@example.com',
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

  let(:'X-Api-Key') { api_key.plain_key }

  before { allow(Security).to receive(:providers).and_return([]) }

  path '/api/v1/security_search' do
    get 'Search securities at the configured providers' do
      tags 'Securities'
      security [ { apiKeyAuth: [] } ]
      description 'Asks external providers, so call it on explicit input only. Results are cached for a few minutes.'
      produces 'application/json'
      parameter name: :q, in: :query, type: :string, required: true, description: 'Ticker, name or ISIN, up to 100 characters'

      let(:q) { 'ACME' }

      response '200', 'search done' do
        schema '$ref' => '#/components/schemas/SecuritySearch'
        run_test!
      end

      response '422', 'empty or too long query (validation_failed)' do
        let(:q) { ' ' }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
