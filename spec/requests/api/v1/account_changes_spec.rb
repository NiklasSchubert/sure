# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/account_changes_controller_test.rb.
RSpec.describe 'API V1 Account Changes', type: :request do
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
      email: 'api-account-changes-user@example.com',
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

  let(:account_id) { account.id }

  path '/api/v1/accounts' do
    post 'Create an account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'The new account belongs to the user of the credentials. The choices for the fields come from GET /api/v1/account_form.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: { '$ref' => '#/components/schemas/AccountWriteRequest' }

      let(:body) { { account: { account_type: 'depository', name: 'Savings', balance: '1500.00', currency: 'USD', subtype: 'savings' } } }

      response '201', 'account created' do
        schema '$ref' => '#/components/schemas/AccountDetails'
        run_test!
      end

      response '422', 'invalid account' do
        let(:body) { { account: { account_type: 'depository', name: '', balance: '1500.00' } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/accounts/{account_id}' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    patch 'Change an account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'For the owner and shares with full control. Fields that are left out keep their value. The balance and currency of a connected account come from its provider and cannot be changed.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: { '$ref' => '#/components/schemas/AccountWriteRequest' }

      let(:body) { { account: { name: 'Everyday account', balance: '1250.00' } } }

      response '200', 'account changed' do
        schema '$ref' => '#/components/schemas/AccountDetails'
        run_test!
      end

      response '422', 'invalid account' do
        let(:body) { { account: { balance: 'a lot' } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Delete an account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'Deletes the account and its transactions in the background. For the owner only. A connected account has to be unlinked first.'
      produces 'application/json'

      response '204', 'deletion started' do
        run_test!
      end

      response '503', 'deletion could not be started, or already was' do
        before { account.mark_for_deletion! }

        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
