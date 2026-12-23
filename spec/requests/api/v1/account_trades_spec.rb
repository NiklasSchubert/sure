# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/account_trades_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Account Trades', type: :request do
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
      email: 'api-account-trades-user@example.com',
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

  let(:account) do
    Account.create!(
      family: family,
      owner: user,
      name: 'Brokerage',
      balance: 1000,
      currency: 'USD',
      accountable: Investment.create!
    )
  end

  let!(:entry) do
    account.entries.create!(
      name: 'Buy 2 shares of ACME',
      date: 2.days.ago.to_date,
      amount: 200,
      currency: 'USD',
      entryable: Trade.new(
        security: Security.create!(ticker: 'ACME', name: 'Acme Inc', offline: true),
        qty: 2,
        price: 100,
        currency: 'USD',
        investment_activity_label: 'Buy'
      )
    )
  end

  let(:account_id) { account.id }

  path '/api/v1/accounts/{account_id}/trades' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    get "List an account's trades with unformatted figures" do
      tags 'Trades'
      security [ { apiKeyAuth: [] } ]
      description 'Newest first, with every decimal the server stores and what the user may do.'
      produces 'application/json'
      parameter name: :page, in: :query, type: :integer, required: false, description: 'Page number (default: 1)'
      parameter name: :per_page, in: :query, type: :integer, required: false, description: 'Items per page (default: 25, max: 100)'

      response '200', 'trades listed' do
        schema '$ref' => '#/components/schemas/AccountTradeCollection'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/accounts/{account_id}/trades/{id}' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'
    parameter name: :id, in: :path, type: :string, description: 'Trade ID'

    let(:id) { entry.trade.id }

    patch 'Update a trade' do
      tags 'Trades'
      security [ { apiKeyAuth: [] } ]
      description 'The edits the web offers, including the fee. Works out amount, name and label from side, quantity, ' \
                  'price and fee, and recalculates the account in the background.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :trade, in: :body, schema: { '$ref' => '#/components/schemas/AccountTradeUpdateRequest' }

      let(:trade) { { trade: { qty: '2.5', price: '99.123456', fee: '1' } } }

      response '200', 'trade updated' do
        schema '$ref' => '#/components/schemas/AccountTrade'
        run_test!
      end

      response '404', 'account or trade not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'invalid value (validation_failed)' do
        let(:trade) { { trade: { qty: '0' } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
