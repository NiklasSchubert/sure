# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/account_actions_controller_test.rb.
RSpec.describe 'API V1 Account Actions', type: :request do
  let(:family) do
    Family.create!(
      name: 'API Family',
      currency: 'USD',
      locale: 'en',
      manual_reconciliation: true,
      date_format: '%m-%d-%Y'
    )
  end

  let(:user) do
    family.users.create!(
      email: 'api-account-actions-user@example.com',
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

  path '/api/v1/accounts/{account_id}/enable' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    post 'Enable a disabled account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'For the owner and shares with full control.'
      produces 'application/json'

      response '200', 'account returned' do
        schema '$ref' => '#/components/schemas/AccountDetails'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/accounts/{account_id}/disable' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    post 'Disable an account' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'A disabled account is left out of lists and totals and keeps its history. For the owner and shares with full control.'
      produces 'application/json'

      response '200', 'account returned' do
        schema '$ref' => '#/components/schemas/AccountDetails'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/accounts/{account_id}/set_default' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    post 'Make an account the default for new transactions' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'Applies to the user of the credentials only. The account must be an active, unconnected cash or credit card account.'
      produces 'application/json'

      response '200', 'account returned' do
        schema '$ref' => '#/components/schemas/AccountDetails'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/accounts/{account_id}/remove_default' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    post 'Stop using an account as the default' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'Applies to the user of the credentials only.'
      produces 'application/json'

      response '200', 'account returned' do
        schema '$ref' => '#/components/schemas/AccountDetails'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/accounts/{account_id}/unlink' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    post 'Unlink an account from its provider' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'The account becomes a manual one and keeps its history. For admins who own the account or have full control.'
      produces 'application/json'

      response '200', 'account unlinked' do
        before do
          item = family.simplefin_items.create!(name: 'Bank', access_url: 'https://bridge.example/docs')
          simplefin_account = item.simplefin_accounts.create!(
            name: 'Checking', account_id: 'docs-account', account_type: 'checking', currency: 'USD', current_balance: 1000
          )
          AccountProvider.create!(account: account, provider: simplefin_account)
        end

        schema '$ref' => '#/components/schemas/AccountDetails'
        run_test!
      end

      response '422', 'account not linked' do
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

  path '/api/v1/accounts/{account_id}/reconcile_all' do
    parameter name: :account_id, in: :path, type: :string, description: 'Account ID'

    post 'Set the reconciliation status of all transactions' do
      tags 'Accounts'
      security [ { apiKeyAuth: [] } ]
      description 'For the owner and shares with full control of an unconnected account, while manual reconciliation is turned on.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: { '$ref' => '#/components/schemas/AccountReconciliationRequest' }

      let(:body) { { reconciled_status: 'reconciled' } }

      response '200', 'transactions updated' do
        schema '$ref' => '#/components/schemas/AccountReconciliationResult'
        run_test!
      end

      response '422', 'unknown status' do
        let(:body) { { reconciled_status: 'done' } }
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
