# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/import_setups_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Import Setups', type: :request do
  let(:family) do
    Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y')
  end

  let(:user) do
    family.users.create!(
      email: 'api-import-setups-user@example.com',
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

  let(:content) { "date,amount,category\n2024-05-15,-45.99,Groceries\n" }
  let(:import) do
    setup = Import::Setup.start!(family: family, type: 'TransactionImport', content: content, account: account)
    setup.configure!(
      'date_col_label' => 'date', 'amount_col_label' => 'amount', 'category_col_label' => 'category', 'date_format' => '%Y-%m-%d',
      'number_format' => '1,234.56', 'amount_type_strategy' => 'signed_amount', 'signage_convention' => 'inflows_positive'
    )
    setup.import
  end
  let(:import_id) { import.id }

  path '/api/v1/import_setups' do
    get 'List the kinds of import that can be set up' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'Other kinds need the web app. Guests cannot import categories, merchants or rules.'
      produces 'application/json'

      response '200', 'kinds listed' do
        schema type: :object,
               required: %w[data],
               properties: {
                 data: {
                   type: :array,
                   items: {
                     type: :object,
                     required: %w[type allowed],
                     properties: {
                       type: { type: :string, enum: Import::Setup::TYPES },
                       allowed: { type: :boolean, description: 'Whether the caller can set up an import of this kind' }
                     }
                   }
                 }
               }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    post 'Upload a CSV file to set up its import' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'Stores the file (max 10 MB) without importing anything. The answer says which choices to make. Guests cannot import categories, merchants or rules.'
      consumes 'multipart/form-data'
      parameter name: :file, in: :formData, required: true,
                description: 'CSV file',
                schema: {
                  type: :object,
                  required: %w[file type],
                  properties: {
                    file: { type: :string, format: :binary },
                    type: { type: :string, enum: Import::Setup::TYPES },
                    account_id: { type: :string, format: :uuid, description: 'Account all rows go into. Only for transactions and trades' },
                    col_sep: { type: :string, enum: [ ',', ';' ], description: 'Recognized from the header when left out' }
                  }
                }
      parameter name: :type, in: :formData, required: true, schema: { type: :string, enum: Import::Setup::TYPES }

      let(:type) { 'TransactionImport' }
      let(:file) { Rack::Test::UploadedFile.new(StringIO.new(content), 'text/csv', true, original_filename: 'import.csv') }
      produces 'application/json'

      response '201', 'file stored' do
        schema '$ref' => '#/components/schemas/ImportSetupResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'a guest who imports family configuration, or an account the caller cannot write to' do
        before { user.update!(role: 'guest') }
        let(:type) { 'CategoryImport' }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'unsuitable file or type. error is one of unsupported_type, file_too_large, invalid_file_type, unreadable_file, validation_failed' do
        let(:type) { 'MonarchImport' }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/imports/{import_id}/setup' do
    parameter name: :import_id, in: :path, type: :string, format: :uuid, required: true

    get 'Show the choices of an import' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'The columns of the file with samples, the choices made and what is still open.'
      produces 'application/json'

      response '200', 'setup shown' do
        schema '$ref' => '#/components/schemas/ImportSetupResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:import_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'a kind of import that is set up in the web app' do
        let(:import) { family.imports.create!(type: 'SureImport') }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    patch 'Read the rows with the chosen columns and formats' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'Replaces rows that were read before. Choices left out stay as they are.'
      consumes 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          **Import::Setup::COLUMN_LABELS.to_h { |name| [ name.to_sym, { type: :string, description: 'Name of a column of the file, empty for none' } ] },
          date_format: { type: :string, description: 'One of date_formats' },
          number_format: { type: :string, enum: Import::NUMBER_FORMATS.keys },
          signage_convention: { type: :string, enum: Import::SIGNAGE_CONVENTIONS },
          amount_type_strategy: { type: :string, enum: Import::AMOUNT_TYPE_STRATEGIES },
          amount_type_identifier_value: { type: :string, description: 'For custom_column: the value of entity_type_col_label to go by' },
          amount_type_inflow_value: { type: :string, enum: Import::SIGNAGE_CONVENTIONS, description: 'For custom_column: inflows_positive when that value means income' }
        }
      }
      let(:body) { { date_col_label: 'date', amount_col_label: 'amount' } }
      produces 'application/json'

      response '200', 'rows read' do
        schema '$ref' => '#/components/schemas/ImportSetupResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:import_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'already published' do
        before { import.update!(status: :complete) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'choices that do not fit the file. error is one of validation_failed, too_many_rows' do
        let(:body) { { date_col_label: 'day' } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/imports/{import_id}/setup/file' do
    parameter name: :import_id, in: :path, type: :string, format: :uuid, required: true

    patch 'Read the columns of the file in another way' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'For a file with another separator or, for transactions, with lines above its header.'
      consumes 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          rows_to_skip: { type: :integer, minimum: 0 },
          col_sep: { type: :string, enum: [ ',', ';' ] }
        }
      }
      let(:body) { { col_sep: ',', rows_to_skip: 0 } }
      produces 'application/json'

      response '200', 'columns read' do
        schema '$ref' => '#/components/schemas/ImportSetupResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:import_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'already published' do
        before { import.update!(status: :complete) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'the file cannot be read like this' do
        let(:body) { { rows_to_skip: 99 } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/imports/{import_id}/setup/template' do
    parameter name: :import_id, in: :path, type: :string, format: :uuid, required: true

    post 'Take over the choices of the last import of this kind' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'The rows are read once the choices are sent.'
      produces 'application/json'

      response '200', 'choices taken over' do
        before { family.imports.create!(type: 'TransactionImport', status: 'complete', account: account) }
        schema '$ref' => '#/components/schemas/ImportSetupResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'not found' do
        let(:import_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'already published' do
        before { import.update!(status: :complete) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'there is no earlier import' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
