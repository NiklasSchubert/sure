# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/account_statement_changes_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Account Statement Changes', type: :request do
  let(:family) do
    Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y')
  end

  let(:user) do
    family.users.create!(
      email: 'api-statement-changes-user@example.com',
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

  path '/api/v1/account_statements/{id}/link' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    patch 'Link a statement to an account' do
      tags 'Account Statements'
      security [ { apiKeyAuth: [] } ]
      description 'Needs an admin or member with write access to the account. Without account_id the suggested account is taken.'
      consumes 'application/json'
      parameter name: :body, in: :body, required: false, schema: {
        type: :object,
        properties: { account_id: { type: :string, format: :uuid } }
      }
      let(:body) { { account_id: account.id } }
      produces 'application/json'

      response '200', 'statement changed' do
        schema '$ref' => '#/components/schemas/AccountStatementResponse'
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

      response '422', 'no account given or suggested' do
        let(:body) { {} }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/account_statements/{id}/unlink' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    patch 'Unlink a statement from its account' do
      tags 'Account Statements'
      security [ { apiKeyAuth: [] } ]
      description 'Looks for a new suggestion. Needs write access to the linked account.'
      produces 'application/json'

      response '200', 'statement changed' do
        schema '$ref' => '#/components/schemas/AccountStatementResponse'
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

  path '/api/v1/account_statements/{id}/reject' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    patch 'Reject the suggested account of a statement' do
      tags 'Account Statements'
      security [ { apiKeyAuth: [] } ]
      description 'The statement stays in the inbox without a suggestion.'
      produces 'application/json'

      response '200', 'statement changed' do
        schema '$ref' => '#/components/schemas/AccountStatementResponse'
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

  path '/api/v1/account_statements/{id}' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    patch 'Change the details of a statement' do
      tags 'Account Statements'
      security [ { apiKeyAuth: [] } ]
      description 'Details left out stay as they are, empty ones are cleared. An unlinked statement gets a new suggestion. Needs write access to the linked account.'
      consumes 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          institution_name_hint: { type: :string, nullable: true, maxLength: 200 },
          account_name_hint: { type: :string, nullable: true, maxLength: 200 },
          account_last4_hint: { type: :string, nullable: true, maxLength: 4 },
          currency: { type: :string, nullable: true },
          period_start_on: { type: :string, format: :date, nullable: true },
          period_end_on: { type: :string, format: :date, nullable: true },
          opening_balance: { type: :string, nullable: true, description: 'Decimal number' },
          closing_balance: { type: :string, nullable: true, description: 'Decimal number' }
        }
      }
      let(:body) { { institution_name_hint: 'Example Bank', period_start_on: '2024-01-01', period_end_on: '2024-01-31', closing_balance: '1500.00' } }
      produces 'application/json'

      response '200', 'statement changed' do
        schema '$ref' => '#/components/schemas/AccountStatementResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'guests cannot use the Statement Vault' do
        before { user.update!(role: 'guest') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'invalid details' do
        let(:body) { { closing_balance: 'much' } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Delete a statement and its file' do
      tags 'Account Statements'
      security [ { apiKeyAuth: [] } ]
      description 'Needs write access to the linked account.'
      produces 'application/json'

      response '204', 'statement deleted' do
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'guests cannot use the Statement Vault' do
        before { user.update!(role: 'guest') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'an import uses the statement' do
        before { family.imports.create!(type: 'TransactionImport', account_statement: statement) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
