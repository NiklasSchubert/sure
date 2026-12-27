# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/transaction_details_controller_test.rb.
RSpec.describe 'API V1 Transaction Details', type: :request do
  let(:family) { Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y') }
  let(:user) do
    family.users.create!(
      email: 'api-transaction-details-user@example.com',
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

  path '/api/v1/transactions/{transaction_id}/details' do
    parameter name: :transaction_id, in: :path, type: :string, required: true, description: 'Transaction ID'

    get 'Show the protection and activity of a transaction' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'What the web shows beside the transaction itself.'
      produces 'application/json'

      response '200', 'details shown' do
        schema type: :object,
          required: %w[can_update protected_from_sync locked_fields takes_activity_label investment_activity_label activity_labels],
          properties: {
            can_update: { type: :boolean },
            protected_from_sync: { type: :boolean, description: 'Whether bank syncs leave it alone since a user changed or imported it.' },
            locked_fields: { type: :array, items: { type: :string } },
            takes_activity_label: { type: :boolean, description: 'True in investment and crypto accounts.' },
            investment_activity_label: { type: :string, nullable: true },
            activity_labels: { type: :array, items: { type: :string } }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'transaction not found' do
        let(:transaction_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    patch 'Set the investment activity' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Null clears it. Needs full access to an investment or crypto account.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[investment_activity_label],
        properties: {
          investment_activity_label: { type: :string, nullable: true, enum: [ *Transaction::ACTIVITY_LABELS, nil ] }
        }
      }

      let(:body) { { investment_activity_label: 'Dividend' } }

      response '200', 'activity set' do
        schema type: :object,
          required: %w[can_update protected_from_sync locked_fields takes_activity_label investment_activity_label activity_labels],
          properties: {
            can_update: { type: :boolean },
            protected_from_sync: { type: :boolean, description: 'Whether bank syncs leave it alone since a user changed or imported it.' },
            locked_fields: { type: :array, items: { type: :string } },
            takes_activity_label: { type: :boolean, description: 'True in investment and crypto accounts.' },
            investment_activity_label: { type: :string, nullable: true },
            activity_labels: { type: :array, items: { type: :string } }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or no full access to the account' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'transaction not found' do
        let(:transaction_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'unknown activity, or the account has none' do
        let(:body) { { investment_activity_label: 'Lottery' } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/transactions/{transaction_id}/details/unlock' do
    parameter name: :transaction_id, in: :path, type: :string, required: true, description: 'Transaction ID'

    post 'Lift the protection from bank syncs' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'The next sync may change the transaction again. Needs full access to the account.'
      produces 'application/json'

      response '200', 'protection lifted' do
        schema type: :object,
          required: %w[can_update protected_from_sync locked_fields takes_activity_label investment_activity_label activity_labels],
          properties: {
            can_update: { type: :boolean },
            protected_from_sync: { type: :boolean, description: 'Whether bank syncs leave it alone since a user changed or imported it.' },
            locked_fields: { type: :array, items: { type: :string } },
            takes_activity_label: { type: :boolean, description: 'True in investment and crypto accounts.' },
            investment_activity_label: { type: :string, nullable: true },
            activity_labels: { type: :array, items: { type: :string } }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or no full access to the account' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'transaction not found' do
        let(:transaction_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
