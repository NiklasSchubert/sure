# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/merchant_enhancements_controller_test.rb.
RSpec.describe 'API V1 Merchant Enhancement', type: :request do
  let(:family) { Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y') }
  let(:user) do
    family.users.create!(
      email: 'api-merchant-enhancement-user@example.com',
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
      name: 'Read-only Docs Key',
      key: key,
      scopes: %w[read],
      source: 'mobile'
    )
  end

  let(:'X-Api-Key') { api_key.plain_key }

  path '/api/v1/merchants/enhancement' do
    get 'Show whether AI can improve merchants' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Improving adds websites, and with them logos, to merchants from a bank, and merges duplicates.'
      produces 'application/json'

      response '200', 'state shown' do
        schema type: :object,
          required: %w[available unavailable_reason running enhanceable_count],
          properties: {
            available: { type: :boolean, description: 'Whether the user may start it.' },
            unavailable_reason: { type: :string, nullable: true, enum: [ 'not_configured', 'capability_missing', 'user_disabled', 'no_family_consent', nil ] },
            running: { type: :boolean },
            enhanceable_count: { type: :integer, minimum: 0, description: 'Merchants from a bank that have no website yet.' }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    post 'Improve merchants with AI' do
      tags 'Merchants'
      security [ { apiKeyAuth: [] } ]
      description 'Starts in the background. The state tells when it has finished.'
      produces 'application/json'

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '202', 'improvement started' do
        schema '$ref' => '#/components/schemas/SuccessMessage'
        run_test! skip: 'Documentation only; behavior covered by Minitest'
      end

      response '403', 'read-only key, guest user, or AI is not available (error is ai_unavailable, with a reason)' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'already running (error is already_running)' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test! skip: 'Documentation only; behavior covered by Minitest'
      end
    end
  end
end
