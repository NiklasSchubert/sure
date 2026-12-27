# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/recurring_transfer_marks_controller_test.rb.
RSpec.describe 'API V1 Recurring Transfer Marks', type: :request do
  let(:family) { Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y') }
  let(:user) do
    family.users.create!(
      email: 'api-recurring-transfer-user@example.com',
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
  let(:savings) { family.accounts.create!(owner: user, name: 'Savings', balance: 1000, currency: 'USD', accountable: Depository.create!) }
  let(:transfer) do
    Transfer::Creator.new(
      family: family, source_account_id: checking.id, destination_account_id: savings.id, date: Date.current, amount: 125
    ).create
  end

  path '/api/v1/transfers/{id}/mark_as_recurring' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Transfer ID'

    let(:id) { transfer.id }

    post 'Mark a transfer as recurring' do
      tags 'Transfers'
      security [ { apiKeyAuth: [] } ]
      description 'Creates a recurring transfer from it. Needs full access to both accounts.'
      produces 'application/json'

      response '201', 'recurring transfer created' do
        schema '$ref' => '#/components/schemas/RecurringTransaction'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, no full access to both accounts, or recurring transactions are switched off (error is recurring_disabled)' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'transfer not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'a recurring transfer already stands for it' do
        before { RecurringTransaction::TransferMarker.new(transfer).mark! }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'the recurring transfer could not be saved' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test! skip: 'Documentation only; behavior covered by Minitest'
      end
    end
  end
end
