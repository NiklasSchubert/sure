# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/category_changes_controller_test.rb.
RSpec.describe 'API V1 Category Changes', type: :request do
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
      email: 'api-category-changes-user@example.com',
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

  let!(:groceries) { family.categories.create!(name: 'Groceries', color: '#407706', lucide_icon: 'shopping-bag') }
  let!(:supermarket) { family.categories.create!(name: 'Supermarket', color: '#4da568', lucide_icon: 'store') }

  path '/api/v1/categories/{id}' do
    parameter name: :id, in: :path, type: :string, description: 'Category ID'

    let(:id) { supermarket.id }

    patch 'Update a category' do
      tags 'Categories'
      security [ { apiKeyAuth: [] } ]
      description 'Changes the attributes that are sent. Works while categories are locked.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        '$ref' => '#/components/schemas/CategoryUpdateRequest'
      }

      let(:body) { { category: { name: 'Corner shop', color: '#e99537', icon: 'store', parent_id: nil } } }

      response '200', 'category updated' do
        schema '$ref' => '#/components/schemas/CategoryDetail'
        run_test!
      end

      response '400', 'missing category payload' do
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

      response '404', 'category not found (error is not_found)' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'duplicate name, invalid color or parent not allowed' do
        let(:body) { { category: { name: groceries.name } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    delete 'Delete a category' do
      tags 'Categories'
      security [ { apiKeyAuth: [] } ]
      description 'Moves the transactions to the replacement, or leaves them uncategorized without ' \
                  'one. Subcategories become top-level categories, and the budget amounts of the ' \
                  'category are deleted.'
      produces 'application/json'
      parameter name: :replacement_category_id, in: :query, required: false,
                description: 'Category that takes over the transactions',
                schema: { type: :string, format: :uuid }

      response '204', 'category deleted' do
        let(:replacement_category_id) { groceries.id }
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

      response '404', 'category not found (error is not_found)' do
        let(:id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'unknown replacement, or the category itself; nothing is changed' do
        let(:replacement_category_id) { supermarket.id }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end

  path '/api/v1/categories/merge' do
    post 'Merge categories' do
      tags 'Categories'
      security [ { apiKeyAuth: [] } ]
      description 'Moves transactions, budget amounts and subcategories of the sources to the ' \
                  'target and deletes the sources. Budget amounts for the same month are added up. ' \
                  'A category with subcategories cannot be merged into a subcategory.'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        '$ref' => '#/components/schemas/CategoryMergeRequest'
      }

      let(:body) { { target_id: groceries.id, source_ids: [ supermarket.id ] } }

      response '200', 'categories merged, answers with the target' do
        schema '$ref' => '#/components/schemas/CategoryDetail'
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

      response '422', 'unknown category, or merge not allowed; nothing is changed' do
        let(:body) { { target_id: groceries.id, source_ids: [ SecureRandom.uuid ] } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
