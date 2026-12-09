# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/transfer_matches_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Transaction Transfer Match', type: :request do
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
      email: 'api-transfer-match-user@example.com',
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

  let(:savings) do
    Account.create!(
      family: family,
      owner: user,
      name: 'Savings Account',
      balance: 0,
      currency: 'USD',
      accountable: Depository.create!
    )
  end

  let!(:transaction) do
    checking.entries.create!(
      name: 'To savings',
      date: Date.current,
      amount: 250,
      currency: 'USD',
      entryable: Transaction.new
    ).transaction
  end

  let!(:counterpart) do
    savings.entries.create!(
      name: 'From checking',
      date: Date.current,
      amount: -250,
      currency: 'USD',
      entryable: Transaction.new
    ).transaction
  end

  let(:transaction_id) { transaction.id }

  path '/api/v1/transactions/{transaction_id}/transfer_match' do
    parameter name: :transaction_id, in: :path, type: :string, description: 'Transaction ID'

    get 'List what a transaction could be matched with as a transfer' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Returns the opposite transactions that could pair with this one, likeliest ' \
                  'first, and the accounts where the missing side could be booked instead. ' \
                  'Both are limited to accounts the user can write to.'
      produces 'application/json'

      response '200', 'match options returned' do
        schema '$ref' => '#/components/schemas/TransferMatchOptions'
        run_test!
      end

      response '404', 'transaction not found' do
        let(:transaction_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    post 'Match a transaction as a transfer' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Links the transaction into a confirmed transfer, either with an opposite ' \
                  'transaction from the candidates or with a new transaction booked in a ' \
                  'target account. Returns the transaction.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :transfer_match, in: :body, schema: { '$ref' => '#/components/schemas/TransferMatchRequest' }

      let(:transfer_match) { { transfer_match: { counterpart_transaction_id: counterpart.id } } }

      response '201', 'transfer matched' do
        schema '$ref' => '#/components/schemas/Transaction'
        run_test!
      end

      response '422', 'neither or both of counterpart and account given, or the pair cannot form a transfer' do
        let(:transfer_match) { { transfer_match: {} } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'counterpart or account not found' do
        let(:transfer_match) { { transfer_match: { target_account_id: SecureRandom.uuid } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Mark a transaction as not a transfer' do
      tags 'Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Rejects every pair the transfer hint offered for this transaction, so neither ' \
                  'the hint nor automatic matching suggests them again. Returns the transaction.'
      produces 'application/json'

      response '200', 'hint dismissed' do
        schema '$ref' => '#/components/schemas/Transaction'
        run_test!
      end
    end
  end
end
