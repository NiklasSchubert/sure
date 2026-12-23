# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/budget_rollovers_controller_test.rb.
RSpec.describe 'API V1 Budget Rollovers', type: :request do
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
      email: 'api-budget-rollovers-user@example.com',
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

  let(:budget) do
    family.budgets.create!(
      start_date: Date.current.beginning_of_month,
      end_date: Date.current.end_of_month,
      budgeted_spending: 3000,
      expected_income: 5000,
      currency: 'USD'
    )
  end

  let(:budget_category) do
    category = family.categories.create!(name: 'Travel', color: '#22c55e')
    budget.budget_categories.create!(category: category, budgeted_spending: 200, currency: 'USD')
  end

  path '/api/v1/budget_categories/{budget_category_id}/rollover' do
    parameter name: :budget_category_id, in: :path, required: true, description: 'Budget category ID',
              schema: { type: :string, format: :uuid }

    patch 'Switch the rollover of a budget category on or off' do
      tags 'Budget Categories'
      security [ { apiKeyAuth: [] } ]
      description 'Whether what is left of the category at the end of a month is added to the next one. ' \
                  'The choice also applies to every later budget of the same owner. Overspending is not carried over.'
      consumes 'application/json'
      produces 'application/json'

      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[enabled],
        properties: {
          enabled: { type: :boolean }
        }
      }

      let(:budget_category_id) { budget_category.id }
      let(:body) { { enabled: true } }

      response '200', 'rollover switched' do
        schema '$ref' => '#/components/schemas/BudgetRolloverResult'
        run_test!
      end

      response '400', 'enabled is missing' do
        let(:body) { {} }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '403', 'insufficient scope' do
        let(:'X-Api-Key') { read_only_api_key.plain_key }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '404', 'budget category not found, or its budget is shared without write access' do
        let(:budget_category_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'error is uncategorized for spending without a category, which has no rollover, ' \
                      'or validation_failed when enabled is not a boolean' do
        let(:budget_category_id) { BudgetCategory.uncategorized.id }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
