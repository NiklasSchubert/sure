# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/import_setup_rows_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Import Setup Rows', type: :request do
  let(:family) do
    Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y')
  end

  let(:user) do
    family.users.create!(
      email: 'api-import-rows-user@example.com',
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
  let(:id) { import.rows.first.id }

  path '/api/v1/imports/{import_id}/setup/rows' do
    parameter name: :import_id, in: :path, type: :string, format: :uuid, required: true

    get 'List the rows of an import' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'In the order of the file.'
      parameter name: :page, in: :query, type: :integer, required: false
      parameter name: :per_page, in: :query, type: :integer, required: false, description: 'At most 100'
      parameter name: :invalid, in: :query, type: :boolean, required: false, description: 'Only rows with problems'
      produces 'application/json'

      response '200', 'page shown' do
        schema type: :object,
               required: %w[data meta],
               properties: {
                 data: { type: :array, maxItems: 100, items: { '$ref' => '#/components/schemas/ImportSetupRow' } },
                 meta: { '$ref' => '#/components/schemas/Pagination' }
               }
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
    end
  end

  path '/api/v1/imports/{import_id}/setup/rows/{id}' do
    parameter name: :import_id, in: :path, type: :string, format: :uuid, required: true
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    patch 'Correct a row' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'Values left out stay as they are. The values of the rows are assigned anew.'
      consumes 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          **Import::Setup::EDITABLE_ROW_FIELDS.index_with { { type: :string } }
        }
      }
      let(:body) { { date: '2024-05-16' } }
      produces 'application/json'

      response '200', 'row changed' do
        schema type: :object, required: %w[data], properties: { data: { '$ref' => '#/components/schemas/ImportSetupRow' } }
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

    delete 'Leave a row out' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'Until the rows are read from the file again.'
      produces 'application/json'

      response '204', 'row left out' do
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
end
