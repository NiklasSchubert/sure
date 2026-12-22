# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/merchant_changes_controller_test.rb.
RSpec.describe 'API V1 Merchant Changes', type: :request do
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
      email: 'api-merchant-changes-user@example.com',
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

  let(:read_only_api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.create!(
      user: user,
      name: 'Read Only Docs Key',
      key: key,
      scopes: %w[read],
      source: 'mobile'
    )
  end

  let(:'X-Api-Key') { api_key.plain_key }

  let!(:bakery) { family.merchants.create!(name: 'Bakery', color: '#e99537', website_url: 'bakery.example') }
  let!(:corner_bakery) { family.merchants.create!(name: 'Corner Bakery', color: '#4da568') }

  path '/api/v1/merchants' do
    post 'Import merchants from CSV, or create one from JSON' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'A JSON merchant object creates one merchant and answers with a MerchantDetail. ' \
                  'A CSV file as multipart/form-data imports many and answers with a MerchantImportResult.'
      consumes 'application/json'
      produces 'application/json'
      # merchants_spec.rb documents the CSV body of the same operation
      metadata[:operation][:requestBody] = {
        content: {
          'application/json' => { schema: { '$ref' => '#/components/schemas/MerchantWriteRequest' } }
        }
      }
      parameter name: :body, in: :body, required: true

      let(:body) { { merchant: { name: 'Florist', color: '#df4e92', website_url: 'florist.example' } } }

      response '201', 'merchant created, or merchants imported' do
        schema oneOf: [
          { '$ref' => '#/components/schemas/MerchantDetail' },
          { '$ref' => '#/components/schemas/MerchantImportResult' }
        ]
        run_test!
      end

      response '400', 'merchant is empty or not an object' do
        let(:body) { { merchant: {} } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or guest user' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'missing file, invalid CSV, name missing or taken, or invalid color' do
        let(:body) { { merchant: { name: bakery.name } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/merchants/{id}' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Merchant ID'

    let(:id) { corner_bakery.id }

    patch 'Update a merchant' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Changes the attributes that are sent. Other families share a ProviderMerchant: a new ' \
                  'name or website moves the transactions and rules of this family to a FamilyMerchant ' \
                  'of its own, which is the answer and has another id. A color alone changes nothing there.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        '$ref' => '#/components/schemas/MerchantWriteRequest'
      }

      let(:body) { { merchant: { name: 'Old Bakery', color: '#c44fe9', website_url: '' } } }

      response '200', 'merchant updated' do
        schema '$ref' => '#/components/schemas/MerchantDetail'
        run_test!
      end

      response '400', 'missing merchant payload' do
        let(:body) { {} }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or guest user' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'merchant not found (error is not_found)' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'name missing or taken, or invalid color' do
        let(:body) { { merchant: { name: bakery.name } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Delete a merchant' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Leaves the transactions without a merchant. A FamilyMerchant is deleted together with ' \
                  'its recurring transactions. A ProviderMerchant is only taken off the transactions of ' \
                  'this family.'
      produces 'application/json'

      response '204', 'merchant deleted' do
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or guest user' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'merchant not found (error is not_found)' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/merchants/merge' do
    post 'Merge merchants' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Moves the transactions, recurring transactions with their payments, and rules of the ' \
                  'sources to the target. A FamilyMerchant among the sources is deleted; a ' \
                  'ProviderMerchant stays for other families. When two of the merchants have the same ' \
                  'recurring transaction, an ended or suggested one without payments gives way; ' \
                  'otherwise nothing is merged and the error is recurring_series_conflict.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        '$ref' => '#/components/schemas/MerchantMergeRequest'
      }

      let(:body) { { target_id: bakery.id, source_ids: [ corner_bakery.id ] } }

      response '200', 'merchants merged, answers with the target' do
        schema '$ref' => '#/components/schemas/MerchantDetail'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or guest user' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'unknown merchant, no source besides the target, or recurring_series_conflict; nothing is changed' do
        let(:body) { { target_id: bakery.id, source_ids: [ SecureRandom.uuid ] } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
