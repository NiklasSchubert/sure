# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/account_sharings_controller_test.rb.
RSpec.describe 'API V1 Account Sharing', type: :request do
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
      email: 'api-account-sharings-user@example.com',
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

  let(:member) do
    family.users.create!(
      email: 'api-account-sharings-member@example.com',
      password: 'password123',
      password_confirmation: 'password123'
    )
  end

  path '/api/v1/accounts/{account_id}/sharing' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    get 'Show who an account is shared with' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'Only the owner sees the members.'
      produces 'application/json'

      response '200', 'sharing returned' do
        schema '$ref' => '#/components/schemas/AccountSharing'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    patch 'Change who an account is shared with' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'For the owner only. Members who are left out keep what they have.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: { '$ref' => '#/components/schemas/AccountSharingRequest' }

      let(:body) { { members: [ { user_id: member.id, shared: true, permission: 'read_only' } ] } }

      response '200', 'sharing changed' do
        schema '$ref' => '#/components/schemas/AccountSharing'
        run_test!
      end

      response '422', 'invalid permission' do
        let(:body) { { members: [ { user_id: member.id, shared: true, permission: 'admin' } ] } }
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

  path '/api/v1/accounts/{account_id}/sharing/finance_inclusion' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    patch 'Decide whether a shared account counts in the own finances' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'For members the account is shared with. The accounts of an owner always count.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: { '$ref' => '#/components/schemas/AccountFinanceInclusionRequest' }

      let(:body) { { include_in_finances: false } }

      response '200', 'choice saved' do
        before do
          account.update!(owner: member)
          account.share_with!(user)
        end

        schema '$ref' => '#/components/schemas/AccountSharing'
        run_test!
      end

      response '422', 'own account' do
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
