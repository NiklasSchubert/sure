# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/automatic_imports_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Automatic Imports', type: :request do
  let(:family) do
    Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y')
  end

  let(:user) do
    family.users.create!(
      email: 'api-automatic-imports-user@example.com',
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

  let(:content) { "date,amount,name\n2024-05-15,-45.99,Grocery Store\n" }
  let(:import) { TransactionImport::AutoConfiguration.new(user: user, account: account).create!(content) }
  let(:id) { import.id }

  path '/api/v1/automatic_imports' do
    post 'Upload a transaction file that needs no choices' do
      tags 'Automatic Imports'
      security [ { apiKeyAuth: [] } ]
      description 'Takes a CSV file (max 10 MB) with the columns of the sample CSV (date, amount, name, currency, category, tags, account, notes) ' \
                  'or of the transactions.csv of a family export, whose dates and amounts can be read in one way only. ' \
                  'Nothing is imported until it is published. A file that needs choices is refused and not stored. ' \
                  'Uploading the same file again returns the import that still waits for it or is running.'
      consumes 'multipart/form-data'
      produces 'application/json'

      parameter name: :file, in: :formData, required: true,
                description: 'CSV file',
                schema: {
                  type: :object,
                  required: [ 'file' ],
                  properties: {
                    file: { type: :string, format: :binary },
                    account_id: { type: :string, format: :uuid, description: 'Account to import into, when the file names none' }
                  }
                }
      parameter name: :account_id, in: :formData, required: false,
                description: 'Account to import into, when the file names none',
                schema: { type: :string, format: :uuid }

      let(:account_id) { account.id }
      let(:file) { Rack::Test::UploadedFile.new(StringIO.new(content), 'text/csv', true, original_filename: 'import.csv') }

      response '201', 'import ready to be published' do
        schema '$ref' => '#/components/schemas/AutomaticImportResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'account not found' do
        let(:account_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'unsuitable file. error is one of file_too_large, invalid_file_type, unreadable_file, columns_unclear, date_format_unclear, number_format_unclear, account_required, accounts_unclear, categories_or_tags_unknown, invalid_rows, too_many_rows, validation_failed' do
        let(:content) { "day,sum\n2024-05-15,1\n" }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/automatic_imports/{id}' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    get 'Show a transaction import with what it will import' do
      tags 'Automatic Imports'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'import shown' do
        schema '$ref' => '#/components/schemas/AutomaticImportResponse'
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

    delete 'Discard an import that was not published' do
      tags 'Automatic Imports'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '204', 'import discarded' do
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

      response '409', 'already published' do
        before { import.update!(status: :complete) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/automatic_imports/{id}/publish' do
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    post 'Publish an import' do
      tags 'Automatic Imports'
      security [ { apiKeyAuth: [] } ]
      description 'Imports the transactions in the background. Repeating the request does not import anything twice.'
      produces 'application/json'

      response '202', 'import queued, or already published' do
        schema '$ref' => '#/components/schemas/AutomaticImportResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'no write access to an account of the import, or a guest whose import brings new categories or tags' do
        before { import && user.update!(role: 'guest') }
        let(:content) { "date,amount,category\n2024-05-15,-45.99,Groceries\n" }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'the same file is being imported right now' do
        before { family.imports.create!(type: 'TransactionImport', status: 'importing', account: account, checksum: import.checksum) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'the import needs choices' do
        let(:id) { family.imports.create!(type: 'TransactionImport').id }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
