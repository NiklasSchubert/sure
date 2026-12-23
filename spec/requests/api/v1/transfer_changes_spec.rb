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
