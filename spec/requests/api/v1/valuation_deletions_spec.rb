# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/valuation_deletions_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Valuation Deletion', type: :request do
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
      email: 'api-valuation-deletions-user@example.com',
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

  let(:id) { entry.id }

  path '/api/v1/valuations/{id}' do
    parameter name: :id, in: :path, type: :string, description: 'Valuation entry ID'

    delete 'Delete a valuation' do
      tags 'Valuations'
      security [ { apiKeyAuth: [] } ]
      description 'Recalculates the balances of the account in the background.'
      produces 'application/json'

      response '200', 'valuation deleted' do
        schema '$ref' => '#/components/schemas/DeleteResponse'
        run_test!
      end

      response '404', 'valuation not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
