# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/transfer_reviews_controller_test.rb.
RSpec.describe 'API V1 Transfer Review', type: :request do
  let(:family) { Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y') }
  let(:user) do
    family.users.create!(
      email: 'api-transfer-review-user@example.com',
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

  before { user.update!(role: 'admin') }

  let(:checking) { family.accounts.create!(owner: user, name: 'Checking', balance: 1000, currency: 'USD', accountable: Depository.create!) }
  let(:savings) { family.accounts.create!(owner: user, name: 'Savings', balance: 1000, currency: 'USD', accountable: Depository.create!) }
  let!(:transfer) do
    outflow = checking.entries.create!(name: 'To savings', date: Date.current, amount: 100, currency: 'USD', entryable: Transaction.new)
    inflow = savings.entries.create!(name: 'From checking', date: Date.current, amount: -100, currency: 'USD', entryable: Transaction.new)
    Transfer.create!(outflow_transaction: outflow.transaction, inflow_transaction: inflow.transaction)
  end

  path '/api/v1/transfer_review' do
    get 'List automatic matches waiting for an answer' do
      tags 'Transfers'
      security [ { apiKeyAuth: [] } ]
      description 'Pending matches between accounts the user can see, newest first.'
      produces 'application/json'
      parameter name: :page, in: :query, type: :integer, required: false
      parameter name: :per_page, in: :query, type: :integer, required: false, description: 'At most 100, 25 by default'

      response '200', 'matches listed' do
        schema type: :object,
          required: %w[enabled can_switch transfers pagination],
          properties: {
            enabled: { type: :boolean, description: 'Whether transfers are matched automatically.' },
            can_switch: { type: :boolean, description: 'True for admins.' },
            transfers: {
            type: :array,
            items: {
              type: :object,
              required: %w[id can_answer outflow_transaction inflow_transaction],
              properties: {
                id: { type: :string, format: :uuid },
                can_answer: { type: :boolean, description: 'Whether the user may change both accounts.' },
                outflow_transaction: { '$ref' => '#/components/schemas/TransferTransactionSide' },
                inflow_transaction: { '$ref' => '#/components/schemas/TransferTransactionSide' }
              }
            }
          },
            pagination: { '$ref' => '#/components/schemas/Pagination' }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    post 'Confirm or reject automatic matches' do
      tags 'Transfers'
      security [ { apiKeyAuth: [] } ]
      description 'Leaves out matches the user may not change and those answered meanwhile. A rejected pair is never suggested again.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[status transfer_ids],
        properties: {
          status: { type: :string, enum: %w[confirmed rejected] },
          transfer_ids: { type: :array, minItems: 1, items: { type: :string, format: :uuid } }
        }
      }

      let(:body) { { status: 'confirmed', transfer_ids: [ transfer.id ] } }

      response '200', 'matches answered' do
        schema type: :object,
          required: %w[answered_count],
          properties: {
            answered_count: { type: :integer, minimum: 0 }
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

      response '422', 'unknown status, or no transfer ids' do
        let(:body) { { status: 'pending', transfer_ids: [ transfer.id ] } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    patch 'Switch automatic matching' do
      tags 'Transfers'
      security [ { apiKeyAuth: [] } ]
      description 'Only admins may do this. Switching it off removes the matches still waiting for an answer.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[enabled],
        properties: {
          enabled: { type: :boolean }
        }
      }

      let(:body) { { enabled: true } }

      response '200', 'matching switched' do
        schema type: :object,
          required: %w[enabled],
          properties: {
            enabled: { type: :boolean }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or not an admin' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'enabled is neither true nor false' do
        let(:body) { { enabled: 'off' } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
