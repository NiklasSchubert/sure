# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/transfer_changes_controller_test.rb.
RSpec.describe 'API V1 Transfer Changes', type: :request do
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

  let(:checking) { family.accounts.create!(owner: user, name: 'Checking', balance: 1000, currency: 'USD', accountable: Depository.create!) }
  let(:loan) { family.accounts.create!(owner: user, name: 'Car loan', balance: 9000, currency: 'USD', accountable: Loan.create!) }
  let(:idempotency_key) { SecureRandom.uuid }
  let(:transfer) do
    Transfer::Creator.new(
      family: family,
      source_account_id: checking.id,
      destination_account_id: loan.id,
      date: Date.current,
      amount: 125,
      idempotency_key: idempotency_key
    ).create
  end

  path '/api/v1/transfers' do
    post 'Create a transfer' do
      tags 'Transfers'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      description 'Answers 503 when interrupted by a concurrent change; repeat it with the same key then. Moves money between two accounts the user can write to, booking both sides as the web form does. ' \
                  'Repeating a request with the same `idempotency_key` returns the transfer it already created (200) ' \
                  'instead of a duplicate. JSON numbers are read exactly as written, without rounding. A value of the ' \
                  'wrong type is rejected with a 422 instead of being ignored.'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          transfer: {
            type: :object,
            properties: {
              from_account_id: { type: :string, format: :uuid },
              to_account_id: { type: :string, format: :uuid },
              amount: { oneOf: [ { type: :number }, { type: :string } ], description: 'Positive, at most 4 decimal places, in the currency of the source account' },
              date: { type: :string, format: :date, nullable: true, description: 'Defaults to today' },
              exchange_rate: {
                anyOf: [ { type: :number, nullable: true }, { type: :string, nullable: true } ],
                description: 'Source-to-destination rate, greater than 0. Only for accounts in different currencies. Without it and without a received_amount, the rate of the day is used.'
              },
              received_amount: {
                anyOf: [ { type: :number, nullable: true }, { type: :string, nullable: true } ],
                description: 'What arrives, in the currency of the destination account, instead of an exchange_rate'
              },
              source_fee_amount: {
                anyOf: [ { type: :number, nullable: true }, { type: :string, nullable: true } ],
                description: 'Zero or more, booked on the source account in addition to the amount'
              },
              destination_fee_amount: {
                anyOf: [ { type: :number, nullable: true }, { type: :string, nullable: true } ],
                description: 'Zero or more, booked on the destination account'
              },
              tag_ids: { type: :array, nullable: true, items: { type: :string, format: :uuid } },
              notes: { type: :string, nullable: true },
              idempotency_key: { type: :string, format: :uuid, nullable: true, description: 'Makes retries safe. Reusing it with other values returns 409, except for other notes, which are ignored. A key only counts within its from_account_id: the same key with another source account makes a separate transfer.' }
            },
            required: %w[from_account_id to_account_id amount]
          }
        },
        required: %w[transfer]
      }

      let(:amount) { 125 }
      let(:body) do
        {
          transfer: {
            from_account_id: checking.id,
            to_account_id: loan.id,
            amount: amount,
            date: Date.current.to_s,
            idempotency_key: idempotency_key
          }
        }
      end

      response '201', 'transfer created' do
        schema '$ref' => '#/components/schemas/TransferDetails'

        run_test!
      end

      response '200', 'repeated request: the transfer already created for this idempotency_key' do
        schema '$ref' => '#/components/schemas/TransferDetails'

        before { transfer }

        run_test!
      end

      response '400', 'missing transfer parameter' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { {} }

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '403', 'insufficient scope, or no write access to both accounts' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { read_only_api_key.plain_key }

        run_test!
      end

      response '404', 'account not found or disabled' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { transfer: { from_account_id: checking.id, to_account_id: SecureRandom.uuid, amount: 10 } } }

        run_test!
      end

      response '409', 'idempotency_key was already used for a different transfer' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:amount) { 999 }

        before { transfer }

        run_test!
      end

      response '422', 'validation_failed, or exchange_rate_unavailable when no rate is known' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:amount) { 0 }

        run_test!
      end
    end
  end

  path '/api/v1/transfers/{id}' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Transfer ID'

    delete 'Remove a transfer' do
      tags 'Transfers'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'
      description 'Answers 503 when interrupted by a concurrent change; repeat it then. Keeps both transactions, which count as income and spending again, and deletes the fees of the ' \
                  'transfer. Needs write access to one of the two accounts and to every account with a fee.'

      let(:id) { transfer.id }

      response '200', 'transfer removed' do
        schema '$ref' => '#/components/schemas/TransferRemoval'

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '403', 'insufficient scope, or no write access' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { read_only_api_key.plain_key }

        run_test!
      end

      response '404', 'transfer not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:id) { SecureRandom.uuid }

        run_test!
      end
    end
  end
end
