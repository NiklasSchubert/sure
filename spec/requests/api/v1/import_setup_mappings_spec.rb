# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/import_setup_mappings_controller_test.rb, per
# docs/llm-guides/api-endpoint-consistency.md.
RSpec.describe 'API V1 Import Setup Mappings', type: :request do
  let(:family) do
    Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y')
  end

  let(:user) do
    family.users.create!(
      email: 'api-import-mappings-user@example.com',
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
  let(:id) { import.mappings.categories.first.id }
  let(:step) { 'categories' }

  path '/api/v1/imports/{import_id}/setup/mappings' do
    parameter name: :import_id, in: :path, type: :string, format: :uuid, required: true

    get 'List the values of a column and where they go' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'With everything a value can go to. Accounts are those the caller can write to.'
      parameter name: :step, in: :query, required: true, schema: { type: :string, enum: %w[categories tags accounts account_types] }
      parameter name: :page, in: :query, type: :integer, required: false
      parameter name: :per_page, in: :query, type: :integer, required: false, description: 'At most 100'
      produces 'application/json'

      response '200', 'page shown' do
        schema type: :object,
               required: %w[data meta],
               properties: {
                 data: { type: :array, maxItems: 100, items: { '$ref' => '#/components/schemas/ImportSetupMapping' } },
                 meta: {
                   allOf: [ { '$ref' => '#/components/schemas/Pagination' } ],
                   type: :object,
                   required: %w[creates_records options],
                   properties: {
                     creates_records: { type: :boolean, description: 'Whether the caller may have the import create new records' },
                     options: {
                       type: :array,
                       items: {
                         type: :object,
                         required: %w[id name],
                         properties: {
                           id: { type: :string },
                           name: { type: :string },
                           parent_name: { type: :string, nullable: true, description: 'Of a subcategory' }
                         }
                       }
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

      response '404', 'not found' do
        let(:import_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'the import has no such step' do
        let(:step) { 'account_types' }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/imports/{import_id}/setup/mappings/{id}' do
    parameter name: :import_id, in: :path, type: :string, format: :uuid, required: true
    parameter name: :id, in: :path, type: :string, format: :uuid, required: true

    patch 'Choose where a value goes' do
      tags 'Import Setup'
      security [ { apiKeyAuth: [] } ]
      description 'Without target_id and create it goes nowhere, which accounts and account types do not allow.'
      consumes 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        properties: {
          target_id: { type: :string, nullable: true, description: 'Id of one of the options' },
          create: { type: :boolean, description: 'Create a record of this name when the import is published' }
        }
      }
      let(:body) { { create: true } }
      produces 'application/json'

      response '200', 'choice stored' do
        schema type: :object, required: %w[data], properties: { data: { '$ref' => '#/components/schemas/ImportSetupMapping' } }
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

      response '422', 'the value cannot go there' do
        let(:body) { { target_id: SecureRandom.uuid } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
