# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/recurring_detections_controller_test.rb.
RSpec.describe 'API V1 Recurring Detection', type: :request do
  let(:family) { Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y') }
  let(:user) do
    family.users.create!(
      email: 'api-recurring-detection-user@example.com',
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

  path '/api/v1/recurring_detection' do
    get 'Show whether recurring transactions are on' do
      tags 'Recurring Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'The switch applies to the whole family.'
      produces 'application/json'

      response '200', 'switch shown' do
        schema type: :object,
          required: %w[enabled],
          properties: {
            enabled: { type: :boolean }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    patch 'Switch recurring transactions' do
      tags 'Recurring Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Switches detection and bills for the whole family. Nothing is deleted.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[enabled],
        properties: {
          enabled: { type: :boolean }
        }
      }

      let(:body) { { enabled: true } }

      response '200', 'recurring transactions switched' do
        schema type: :object,
          required: %w[enabled],
          properties: {
            enabled: { type: :boolean }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'enabled is neither true nor false' do
        let(:body) { { enabled: 'off' } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/recurring_detection/identify' do
    post 'Detect recurring transactions now' do
      tags 'Recurring Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Looks for patterns in the transactions of the family and answers when it is done.'
      produces 'application/json'

      response '200', 'patterns detected' do
        schema type: :object,
          required: %w[identified_count],
          properties: {
            identified_count: { type: :integer, minimum: 0 }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '409', 'a detection is already running (error is already_running)' do
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test! skip: 'Documentation only; behavior covered by Minitest'
      end
    end
  end

  path '/api/v1/recurring_detection/cleanup' do
    post 'Pause stale recurring transactions' do
      tags 'Recurring Transactions'
      security [ { apiKeyAuth: [] } ]
      description 'Marks recurring transactions as inactive that have not come for a long time.'
      produces 'application/json'

      response '200', 'stale ones paused' do
        schema type: :object,
          required: %w[cleaned_up_count],
          properties: {
            cleaned_up_count: { type: :integer, minimum: 0 }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
