# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/recurring_marks_controller_test.rb.
RSpec.describe 'API V1 Transaction Mark As Recurring', type: :request do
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
      email: 'api-recurring-mark-user@example.com',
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

  let(:transaction) do
    account.entries.create!(
      name: 'Gym membership',
      date: Date.current,
      amount: 30,
      currency: 'USD',
      entryable: Transaction.new
    ).transaction
  end

  let(:id) { transaction.id }

  path '/api/v1/transactions/{id}/mark_as_recurring' do
    parameter name: :id, in: :path, type: :string, description: 'Transaction ID'

    post 'Mark a transaction as recurring' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Creates a manual recurring transaction from the transaction, with the ' \
                  'expected amount range taken from similar transactions of the past six ' \
                  'months. Needs write access to the account.'
      produces 'application/json'

      response '201', 'recurring transaction created' do
        schema '$ref' => '#/components/schemas/RecurringTransaction'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or no write access to the account' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'transaction not found (error is not_found)' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'a recurring transaction already covers it' do
        before { RecurringTransaction.create_from_transaction(transaction) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'the recurring transaction would be invalid' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test! skip: 'Documentation only; behavior covered by Minitest'
      end
    end
  end
end
