# frozen_string_literal: true

require 'swagger_helper'

RSpec.describe 'API V1 Merchants', type: :request do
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
      email: 'api-user@example.com',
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

  let!(:family_merchant) { family.merchants.create!(name: 'Coffee Shop') }

  path '/api/v1/merchants' do
    get 'List merchants' do
      parameter name: :'X-Sure-Client', in: :header, required: false,
                description: 'Optional client category for daily installation telemetry. Also supported on other authenticated API v1 endpoints; not authentication.',
                schema: { type: :string, enum: %w[sure_cli flutter_android flutter_ios swift_mobile other unknown] }
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'merchants listed' do
        schema type: :array, items: { '$ref' => '#/components/schemas/MerchantDetail' }

        run_test!
      end
    end

    post 'Import merchants from CSV, or create one from JSON' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      consumes 'multipart/form-data'
      produces 'application/json'

      parameter name: :file, in: :formData, required: true,
                description: 'CSV file with columns: name* (required), color, website_url',
                schema: {
                  type: :object,
                  required: [ 'file' ],
                  properties: {
                    file: { type: :string, format: :binary }
                  }
                }

      let(:file) do
        Rack::Test::UploadedFile.new(
          StringIO.new("name,color,website_url\nCoffee Shop,#e99537,https://coffeeshop.com"),
          'text/csv',
          true,
          original_filename: 'merchants.csv'
        )
      end

      response '201', 'merchants imported' do
        schema oneOf: [
          { '$ref' => '#/components/schemas/MerchantDetail' },
          { '$ref' => '#/components/schemas/MerchantImportResult' }
        ]

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { nil }
        run_test!
      end

      response '403', 'guest users cannot import merchants' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:user) do
          family.users.create!(
            email: 'api-guest@example.com',
            password: 'password123',
            password_confirmation: 'password123',
            role: 'guest'
          )
        end

        run_test!
      end

      response '422', 'missing file or invalid CSV' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:file) { nil }
        run_test!
      end
    end
  end

  path '/api/v1/merchants/{id}' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Merchant ID'

    get 'Retrieve a merchant' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'merchant retrieved' do
        schema '$ref' => '#/components/schemas/MerchantDetail'

        let(:id) { family_merchant.id }

        run_test!
      end

      response '404', 'merchant not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:id) { SecureRandom.uuid }

        run_test!
      end
    end
  end

  path '/api/v1/merchants/{id}/logo' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Visible merchant ID'
    parameter name: :v, in: :query, type: :string, required: false, description: 'Version for stable cache identity'
    let(:id) { family_merchant.id }

    get 'Download the uploaded merchant logo, or the stored one of its website' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      produces 'image/webp'
      description 'Requires read scope and merchant visibility. Returns the small WebP directly, never a storage redirect. Cache privately; third-party logos remain external URLs.'

      response '200', 'logo image' do
        # Binary responses must not be passed to rswag's JSON body validator.
        metadata[:response][:content] = {
          'image/webp' => { schema: { type: :string, format: :binary } }
        }
        before do
          family_merchant.logo.attach(io: File.open(Rails.root.join('test/fixtures/files/profile_image.png')), filename: 'logo.png', content_type: 'image/png')
        end
        run_test!
      end
      response '401', 'missing or invalid API credentials' do
        let(:'X-Api-Key') { nil }
        run_test!
      end
      response '403', 'read scope required' do
        before { api_key.update_column(:scopes, []) }
        run_test!
      end
      response '404', 'merchant not visible, or no uploaded or stored logo' do
        run_test!
      end
      response '429', 'API rate limit exceeded' do
        run_test! skip: 'Documentation only; rate limiting covered by Minitest'
      end
    end

    post 'Upload a logo for one of the family\'s own merchants' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      consumes 'multipart/form-data'
      produces 'application/json'
      description 'Requires write scope. Replaces the merchant\'s uploaded logo. Takes JPEG, PNG and WebP up to 5 MB.'
      parameter name: :file, in: :formData, required: true,
                schema: { type: :object, required: [ 'file' ], properties: { file: { type: :string, format: :binary } } }
      let(:file) { Rack::Test::UploadedFile.new(Rails.root.join('test/fixtures/files/profile_image.png'), 'image/png') }

      response '200', 'logo uploaded' do
        schema '$ref' => '#/components/schemas/MerchantDetail'
        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:'X-Api-Key') { nil }
        run_test!
      end

      response '403', 'write scope or a role above guest required' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        before { api_key.update_column(:scopes, %w[read]) }
        run_test!
      end

      response '404', 'merchant not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:id) { SecureRandom.uuid }
        run_test!
      end

      response '422', 'no usable image, or a merchant from a provider' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:file) { nil }
        run_test!
      end
    end

    delete 'Remove the uploaded logo of one of the family\'s own merchants' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'
      description 'Requires write scope. The merchant shows the logo of its website again.'

      response '200', 'logo removed' do
        schema '$ref' => '#/components/schemas/MerchantDetail'
        run_test!
      end

      response '404', 'merchant not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        let(:id) { SecureRandom.uuid }
        run_test!
      end
    end
  end
end
