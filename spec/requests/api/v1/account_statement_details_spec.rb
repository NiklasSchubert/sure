# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/account_statement_details_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Account Statement Details', type: :request do
  let(:family) do
    Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y')
  end

  let(:user) do
    family.users.create!(
      email: 'api-statement-details-user@example.com',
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
      accountable: Depository.new
    )
  end

  let(:statement) do
    AccountStatement.create_from_upload!(
      family: family,
      account: nil,
      file: Rack::Test::UploadedFile.new(
        StringIO.new("date,amount\n2024-01-01,1\n"), 'text/csv', true, original_filename: 'statement_2024-01.csv'
      )
    )
  end
  let(:id) { statement.id }

  path '/api/v1/account_statements/{id}/download' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    get 'Download the file of a statement' do
      tags 'Account Statements'
      security [ { apiKeyAuth: [] } ]
      description 'For everyone the linked account is shared with. An unlinked statement needs an admin or member.'
      produces 'application/json'

      response '200', 'file as it was uploaded' do
        # The file is streamed with its own type; only the error responses are JSON.
        metadata[:response][:content] = {
          'application/octet-stream' => { schema: { type: :string, format: :binary } }
        }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/account_statements/{id}/reconciliation' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    get 'Compare the balances of a statement with those of its account' do
      tags 'Account Statements'
      security [ { apiKeyAuth: [] } ]
      description 'For everyone the linked account is shared with. An unlinked statement needs an admin or member.'
      produces 'application/json'

      response '200', 'balances compared' do
        before do
          statement.update!(account: account, currency: 'USD', period_start_on: '2024-01-01', period_end_on: '2024-01-31', opening_balance: 100, closing_balance: 100)
          account.balances.create!(date: '2024-01-01', currency: 'USD', balance: 100, start_cash_balance: 100, start_non_cash_balance: 0)
          account.balances.create!(date: '2024-01-31', currency: 'USD', balance: 90, start_cash_balance: 90, start_non_cash_balance: 0)
        end
        schema '$ref' => '#/components/schemas/AccountStatementReconciliationResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
