# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/recalculations_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Account Recalculation', type: :request do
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
      email: 'api-recalculations-user@example.com',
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
      name: 'Checking Account',
      balance: 1000,
      currency: 'USD',
      accountable: Depository.create!
    )
  end

  let(:account_id) { account.id }

  path '/api/v1/accounts/{account_id}/recalculation' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    get 'Show the latest recalculation of an account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'Balances and holdings are recalculated in the background after an entry of the account ' \
                  'changed. Poll this until in_progress is false before reading them.'
      produces 'application/json'

      response '200', 'recalculation returned' do
        schema '$ref' => '#/components/schemas/AccountRecalculation'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    post 'Recalculate an account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'Does not contact the bank. Answers with the recalculation already in progress, if there is ' \
                  'one. If that was started before a change, it may miss the change: call again once it has ended.'
      produces 'application/json'

      response '202', 'recalculation in progress' do
        schema '$ref' => '#/components/schemas/AccountRecalculation'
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
