# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/category_locks_controller_test.rb.
RSpec.describe 'API V1 Category Lock', type: :request do
  let(:family) { Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y') }
  let(:user) do
    family.users.create!(
      email: 'api-category-lock-user@example.com',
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

  before { user.update!(role: 'admin') }

  path '/api/v1/categories/lock' do
    get 'Show whether categories are locked' do
      tags 'Categories'
      security [ { apiKeyAuth: [] } ]
      description 'A lock stops new categories. Existing ones can still be changed.'
      produces 'application/json'

      response '200', 'lock shown' do
        schema type: :object,
          required: %w[locked can_change can_edit],
          properties: {
            locked: { type: :boolean },
            can_change: { type: :boolean, description: 'Whether the user may change the lock. True for admins.' },
            can_edit: { type: :boolean, description: 'Whether the user may change the categories. False for guests.' }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    patch 'Lock or unlock categories' do
      tags 'Categories'
      security [ { apiKeyAuth: [] } ]
      description 'Only admins may do this.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[locked],
        properties: {
          locked: { type: :boolean }
        }
      }

      let(:body) { { locked: true } }

      response '200', 'lock changed' do
        schema type: :object,
          required: %w[locked can_change can_edit],
          properties: {
            locked: { type: :boolean },
            can_change: { type: :boolean, description: 'Whether the user may change the lock. True for admins.' },
            can_edit: { type: :boolean, description: 'Whether the user may change the categories. False for guests.' }
          }
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'read-only key, or not an admin' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'locked is neither true nor false' do
        let(:body) { { locked: 'yes' } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
