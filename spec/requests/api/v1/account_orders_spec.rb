# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/account_orders_controller_test.rb.
RSpec.describe 'API V1 Account Order', type: :request do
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
      email: 'api-account-orders-user@example.com',
      password: 'password123',
      password_confirmation: 'password123',
      role: 'admin'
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
      name: 'Checking Account',
      balance: 1000,
      currency: 'USD',
      accountable: Depository.create!
    )
  end

  path '/api/v1/account_order' do
    get 'Show the order of the accounts' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'The order in which the user dragged the accounts of each type. It applies while manual is true.'
      produces 'application/json'

      response '200', 'order returned' do
        schema '$ref' => '#/components/schemas/AccountOrder'
        run_test!
      end
    end

    patch 'Save the order of the accounts of one type' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'Also switches the account order of the user to manual.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: { '$ref' => '#/components/schemas/AccountOrderRequest' }

      let(:body) { { account_type: 'depository', account_ids: [ account.id ] } }

      response '200', 'order saved' do
        schema '$ref' => '#/components/schemas/AccountOrder'
        run_test!
      end

      response '422', 'unknown account type' do
        let(:body) { { account_type: 'piggy_bank', account_ids: [] } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
