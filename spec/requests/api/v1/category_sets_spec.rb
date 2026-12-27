# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/category_sets_controller_test.rb.
RSpec.describe 'API V1 Category Sets', type: :request do
  let(:family) { Family.create!(name: 'API Family', currency: 'USD', locale: 'en', date_format: '%m-%d-%Y') }
  let(:user) do
    family.users.create!(
      email: 'api-category-sets-user@example.com',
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

  path '/api/v1/categories/defaults' do
    post 'Add the default categories' do
      tags 'Categories'
      security [ { apiKeyAuth: [] } ]
      description 'Adds those the family does not have yet, named in the language of the user, or of the request when the user has none.'
      produces 'application/json'

      response '204', 'default categories added' do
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

      response '422', 'categories are locked (error is categories_locked)' do
        before { family.update!(categories_locked: true) }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/categories/all' do
    delete 'Delete all categories' do
      tags 'Categories'
      security [ { apiKeyAuth: [] } ]
      description 'Deletes every category of the family with its budget amounts. The transactions stay and become uncategorized. Deletes nothing unless there are exactly count of them.'
      produces 'application/json'
      parameter name: :count, in: :query, required: true,
                schema: { type: :integer, minimum: 0 },
                description: 'How many the user agreed to delete.'

      let(:count) { 0 }

      response '204', 'categories deleted' do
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

      response '409', 'there are more or fewer by now (error is count_changed)' do
        let(:count) { 1 }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'count is missing or no number' do
        let(:count) { 'all' }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
