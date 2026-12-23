# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/account_valuations_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Account Valuations', type: :request do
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
      email: 'api-account-valuations-user@example.com',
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

  let(:account) do
    Account.create!(
      family: family,
      owner: user,
      name: 'Checking Account',
      balance: 1000,
      currency: 'USD',
      accountable: Depository.create!
    )
  end

  let!(:entry) do
    account.entries.create!(
      name: 'Manual balance update',
      date: 2.days.ago.to_date,
      amount: 950,
      currency: 'USD',
      entryable: Valuation.new(kind: 'reconciliation')
    )
  end

  let(:account_id) { account.id }

  path '/api/v1/accounts/{account_id}/valuations' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    get "List an account's valuations with unformatted amounts" do
      tags 'Valuations'
      security [ { apiKeyAuth: [] } ]
      description 'Newest first, with amounts as decimal strings and what the user may do.'
      produces 'application/json'
      parameter name: :page, in: :query, type: :integer, required: false, description: 'Page number (default: 1)'
      parameter name: :per_page, in: :query, type: :integer, required: false, description: 'Items per page (default: 25, max: 100)'

      response '200', 'valuations listed' do
        schema '$ref' => '#/components/schemas/AccountValuationCollection'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/accounts/{account_id}/valuations/preview' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    post 'Preview a new or changed valuation' do
      tags 'Valuations'
      security [ { apiKeyAuth: [] } ]
      description 'Saves nothing. Shows what the account would be worth, for an investment account split into ' \
                  'holdings and cash, and which valuation of the same date a new one would overwrite.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :valuation, in: :body, schema: { '$ref' => '#/components/schemas/ValuationPreviewRequest' }

      let(:valuation) { { valuation: { amount: '1000.50', date: Date.current.to_s } } }

      response '200', 'preview returned' do
        schema '$ref' => '#/components/schemas/ValuationPreview'
        run_test!
      end

      response '404', 'account or valuation not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'invalid amount or date (validation_failed), or a changed valuation would move to the ' \
                      'date of another one (date_taken)' do
        let(:valuation) { { valuation: { amount: 'abc', date: Date.current.to_s } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
