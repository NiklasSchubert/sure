# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/budget_moves_controller_test.rb.
RSpec.describe 'API V1 Budget Moves', type: :request do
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
      email: 'api-budget-moves-user@example.com',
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

  let(:from) { budget_category('Travel', 200) }
  let(:to) { budget_category('Groceries', 400) }

  def budget_category(name, amount)
    category = family.categories.create!(name: name, color: '#22c55e')
    budget.budget_categories.create!(category: category, budgeted_spending: amount, currency: 'USD')
  end

  path '/api/v1/budgets/{budget_id}/moves' do
    parameter name: :budget_id, in: :path, required: true, description: 'Budget ID',
              schema: { type: :string, format: :uuid }

    post 'Move budgeted money between two categories' do
      tags 'Budgets'
      security [ { apiKeyAuth: [] } ]
      description 'Lowers what one category of the budget has allocated and raises another by the same ' \
                  'amount. A parent category can only give what its subcategories do not hold.'
      consumes 'application/json'
      produces 'application/json'

      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[budget_move],
        properties: {
          budget_move: {
            type: :object,
            required: %w[from_id to_id amount],
            properties: {
              from_id: { type: :string, format: :uuid, description: 'Budget category that gives the money' },
              to_id: { type: :string, format: :uuid, description: 'Budget category that receives it' },
              amount: { type: :string, description: 'Amount in major units, above 0, with at most 4 decimals' }
            }
          }
        }
      }

      let(:budget_id) { budget.id }
      let(:body) { { budget_move: { from_id: from.id, to_id: to.id, amount: '50.00' } } }

      response '200', 'money moved' do
        schema '$ref' => '#/components/schemas/BudgetMoveResult'
        run_test!
      end

      response '400', 'a parameter is missing' do
        let(:body) { { budget_move: { from_id: from.id, to_id: to.id } } }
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

      response '404', 'budget not found or shared without write access, or a category of another budget' do
        let(:budget_id) { SecureRandom.uuid }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'error is insufficient_funds, non_positive_amount, same_category or parent_child, ' \
                      'or validation_failed when amount is not a number with at most 4 decimals' do
        let(:body) { { budget_move: { from_id: from.id, to_id: to.id, amount: '500.00' } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
