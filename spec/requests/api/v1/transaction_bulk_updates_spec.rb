# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/transaction_bulk_updates_controller_test.rb.
RSpec.describe 'API V1 Transaction Bulk Update', type: :request do
  let(:family) { Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y') }
  let(:user) do
    family.users.create!(
      email: 'api-transaction-bulk-user@example.com',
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

  let(:brokerage) { family.accounts.create!(owner: user, name: 'Brokerage', balance: 1000, currency: 'USD', accountable: Investment.create!) }
  let(:entry) { brokerage.entries.create!(name: 'Payout', date: Date.current, amount: -20, currency: 'USD', entryable: Transaction.new) }
  let(:transaction_id) { entry.entryable_id }

  path '/api/v1/transactions/bulk_update' do
    post 'Change several transactions at once' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Blank and missing fields change nothing. An account shared for annotating takes merchant and notes, but no date. Transfers keep their date and merchant, parts of a split their date. Leaves out split transactions and those the user cannot change.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[transaction_ids],
        properties: {
          transaction_ids: { type: :array, minItems: 1, items: { type: :string, format: :uuid } },
          date: { type: :string, format: :date },
          merchant_id: { type: :string, format: :uuid },
          notes: { type: :string }
        }
      }

      let(:body) { { transaction_ids: [ transaction_id ], notes: 'Same trip' } }

      response '200', 'transactions changed' do
        schema type: :object,
          required: %w[updated_count transactions],
          properties: {
            updated_count: { type: :integer, minimum: 0 },
            transactions: {
            type: :array,
            description: 'The selected transactions the user can see, changed or not.',
            items: { '$ref' => '#/components/schemas/Transaction' }
          }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'no transaction ids, nothing to change, or a wrong value' do
        let(:body) { { transaction_ids: [ transaction_id ] } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
