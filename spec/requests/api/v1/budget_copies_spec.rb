# frozen_string_literal: true

require 'swagger_helper'

# Documentation only. Behavioral coverage lives in
# test/controllers/api/v1/budget_copies_controller_test.rb.
RSpec.describe 'API V1 Budget Copies', type: :request do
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
      email: 'api-budget-copies-user@example.com',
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

  let!(:previous_budget) do
    family.budgets.create!(
      start_date: 1.month.ago.beginning_of_month,
      end_date: 1.month.ago.end_of_month,
      budgeted_spending: 3000,
      expected_income: 5000,
      currency: 'USD'
    )
  end

  let(:current_month) { Date.current.strftime('%Y-%m') }

  path '/api/v1/budget_copies' do
    get 'List the budgets of a month that can be copied from an earlier one' do
      tags 'Budgets'
      security [ { apiKeyAuth: [] } ]
      description 'One entry per budget the caller may edit that is not set up in that month but was in an ' \
                  'earlier one. Creates nothing.'
      produces 'application/json'
      parameter name: :month, in: :query, required: true, schema: { type: :string, example: '2026-12' },
                description: 'Month the budget period starts in, as YYYY-MM'

      let(:month) { current_month }

      response '200', 'budgets listed' do
        schema '$ref' => '#/components/schemas/BudgetCopyOptionCollection'
        run_test!
      end

      response '401', 'unauthorized' do
        let(:'X-Api-Key') { nil }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'month is not given as YYYY-MM' do
        let(:month) { 'december' }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end

    post 'Set up the budget of a month from the last one' do
      tags 'Budgets'
      security [ { apiKeyAuth: [] } ]
      description 'Copies the totals, category amounts and rollover switches of the last earlier budget of the ' \
                  'same owner that was set up. Creates the budget when the month has none, except for another ' \
                  "member's shared budget."
      consumes 'application/json'
      produces 'application/json'

      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[budget_copy],
        properties: {
          budget_copy: {
            type: :object,
            required: %w[month owner],
            properties: {
              month: { type: :string, example: '2026-12', description: 'Month the budget period starts in, as YYYY-MM' },
              owner: { type: :string, description: '"household", or the ID of the member the personal budget belongs to' }
            }
          }
        }
      }

      let(:body) { { budget_copy: { month: current_month, owner: 'household' } } }

      response '201', 'budget set up' do
        schema '$ref' => '#/components/schemas/Budget'
        run_test!
      end

      response '400', 'a parameter is missing' do
        let(:body) { { budget_copy: { month: current_month } } }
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

      response '404', 'no such budget, or it is shared without write access' do
        let(:body) { { budget_copy: { month: current_month, owner: SecureRandom.uuid } } }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end

      response '422', 'error is already_initialized, no_source or month_out_of_range, or validation_failed ' \
                      'when month is not given as YYYY-MM' do
        before { previous_budget.destroy! }
        schema '$ref' => '#/components/schemas/ErrorResponse'
        run_test!
      end
    end
  end
end
