# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/transaction_reporting_controller_test.rb.
RSpec.describe 'API V1 Transaction Reporting', type: :request do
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
      email: 'api-transaction-reporting-user@example.com',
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
      name: 'Read Only Docs Key',
      key: key,
      scopes: %w[read],
      source: 'mobile'
    )
  end

  let(:'X-Api-Key') { api_key.plain_key }

  let(:checking) do
    Account.create!(
      family: family,
      owner: user,
      name: 'Checking Account',
      balance: 1000,
      currency: 'USD',
      accountable: Depository.create!
    )
  end

  let(:entry) do
    checking.entries.create!(
      name: 'New boiler',
      date: Date.current,
      amount: 120,
      currency: 'USD',
      entryable: Transaction.new
    )
  end

  path '/api/v1/transactions/{transaction_id}/reporting' do
    parameter name: :transaction_id, in: :path, required: true, description: 'Transaction ID',
              schema: { type: :string, format: :uuid }

    patch 'Exclude a transaction or mark it as one-time' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Sets how budgets and reports treat the transaction. Pass one or both fields; one left out ' \
                  'stays as it is. On a booked transaction a change is kept when the account syncs with its bank; ' \
                  'on a pending one it can be lost once the bank books it. Needs full control over the ' \
                  'account. Returns the transaction.'
      consumes 'application/json'
      produces 'application/json'

      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        minProperties: 1,
        properties: {
          excluded: {
            type: :boolean,
            description: 'Whether to leave the transaction out of budgets and reports. Not available for a ' \
                         'transaction that has been split.'
          },
          one_time: {
            type: :boolean,
            description: 'true sets the kind to one_time, whatever it was. false makes a one-time transaction ' \
                         'standard and leaves every other kind alone. Not available for a part of a split.'
          }
        }
      }

      let(:transaction_id) { entry.entryable_id }
      let(:body) { { excluded: true, one_time: false } }

      response '200', 'transaction updated' do
        schema '$ref' => '#/components/schemas/Transaction'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'insufficient scope, or no full control over the account' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'transaction not found' do
        let(:transaction_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'error is split_parent for excluded on a split transaction, split_child for one_time on a ' \
                      'part of a split, or validation_failed when no field is given or one is not a boolean' do
        let(:body) { { excluded: 'maybe' } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
