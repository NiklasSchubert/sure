# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/transfer_details_controller_test.rb.
RSpec.describe 'API V1 Transfer Details', type: :request do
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

  let(:transfer_id) { transfer.id }

  path '/api/v1/transfers/{transfer_id}/details' do
    parameter name: :transfer_id, in: :path, type: :string, required: true, description: 'Transfer ID'

    get 'Show a transfer with what can be changed' do
      tags 'Transfers'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'
      description 'Needs access to one of the two accounts. The side in an account the user cannot see is null.'

      response '200', 'transfer shown' do
        schema '$ref' => '#/components/schemas/TransferDetails'

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '404', 'transfer not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:transfer_id) { SecureRandom.uuid }

        run_test!
      end
    end

    patch 'Change the details of a transfer' do
      tags 'Transfers'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      description 'Answers 503 when interrupted by a concurrent change; repeat it then. Changes only the fields it is given. Needs write access to both accounts; for `tag_ids` alone, ' \
                  'the right to annotate is enough.'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[transfer],
        properties: {
          transfer: {
            type: :object,
            properties: {
              notes: { type: :string, nullable: true },
              category_id: { type: :string, format: :uuid, nullable: true, description: 'Only while `category_editable`. Null clears it.' },
              tag_ids: { type: :array, items: { type: :string, format: :uuid }, description: 'Replaces the tags of both sides.' },
              investment_contribution: { type: :boolean, description: 'Only while `investment_contribution_switchable`.' }
            }
          }
        }
      }

      let(:body) { { transfer: { notes: 'December rate' } } }

      response '200', 'transfer changed' do
        schema '$ref' => '#/components/schemas/TransferDetails'

        run_test!
      end

      response '400', 'nothing to change' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { transfer: {} } }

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

      response '404', 'transfer not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:transfer_id) { SecureRandom.uuid }

        run_test!
      end

      response '422', 'invalid value' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { transfer: { category_id: SecureRandom.uuid } } }

        run_test!
      end
    end
  end
end
