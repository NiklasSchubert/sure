# frozen_string_literal: true

require 'swagger_helper'

RSpec.describe 'API V1 Rule Applications', type: :request do
  let(:family) do
    Family.create!(
      name: 'API Family',
      currency: 'USD',
      locale: 'en',
      date_format: '%m-%d-%Y'
    )
  end

  let(:role) { 'admin' }

  let(:user) do
    family.users.create!(
      email: 'api-user@example.com',
      password: 'password123',
      password_confirmation: 'password123',
      role: role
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

  let!(:coffee_rule) do
    family.rules.build(name: 'Coffee cleanup', resource_type: 'transaction').tap do |rule|
      rule.conditions.build(condition_type: 'transaction_name', operator: 'like', value: 'coffee')
      rule.actions.build(action_type: 'set_transaction_name', value: 'Coffee')
      rule.save!
    end
  end

  path '/api/v1/rules/preview' do
    post 'Preview what an unsaved rule matches' do
      tags 'Rules'
      description 'Changes nothing. Actions are ignored.'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[rule],
        properties: { rule: { '$ref' => '#/components/schemas/RuleDefinition' } }
      }

      let(:body) do
        {
          rule: {
            name: 'Tea',
            conditions: [ { condition_type: 'transaction_name', operator: 'like', value: 'tea' } ],
            actions: [ { action_type: 'set_transaction_name', value: 'Tea' } ]
          }
        }
      end

      response '200', 'matches shown' do
        schema type: :object, required: %w[data], properties: { data: { '$ref' => '#/components/schemas/RulePreview' } }

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '403', 'guests cannot use rules' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:role) { 'guest' }

        run_test!
      end

      response '422', 'invalid conditions' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { rule: { conditions: [ { condition_type: 'transaction_name', operator: '>', value: 'tea' } ] } } }

        run_test!
      end
    end
  end

  path '/api/v1/rules/{id}/preview' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Rule ID'

    let(:id) { coffee_rule.id }

    post 'Preview what a rule would match with unsaved changes' do
      tags 'Rules'
      description 'Changes nothing. Actions are ignored.'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[rule],
        properties: { rule: { '$ref' => '#/components/schemas/RuleDefinition' } }
      }

      let(:body) do
        {
          rule: {
            name: 'Tea',
            conditions: [ { condition_type: 'transaction_name', operator: 'like', value: 'tea' } ],
            actions: [ { action_type: 'set_transaction_name', value: 'Tea' } ]
          }
        }
      end

      response '200', 'matches shown' do
        schema type: :object, required: %w[data], properties: { data: { '$ref' => '#/components/schemas/RulePreview' } }

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '403', 'guests cannot use rules' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:role) { 'guest' }

        run_test!
      end

      response '404', 'rule not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:id) { SecureRandom.uuid }

        run_test!
      end

      response '422', 'invalid conditions' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { rule: { conditions: [ { condition_type: 'transaction_name', operator: '>', value: 'tea' } ] } } }

        run_test!
      end
    end
  end

  path '/api/v1/rules/{id}/confirm' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Rule ID'

    let(:id) { coffee_rule.id }

    get 'Preview what running a rule would touch' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'run previewed' do
        schema type: :object,
               required: %w[data],
               properties: {
                 data: {
                   allOf: [
                     { '$ref' => '#/components/schemas/RulePreview' },
                     {
                       type: :object,
                       required: %w[active_rules_above_count ai_estimate],
                       properties: {
                         active_rules_above_count: { type: :integer, description: 'Active rules that run before this one' },
                         ai_estimate: { '$ref' => '#/components/schemas/RuleAiEstimate' }
                       }
                     }
                   ]
                 }
               }

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '403', 'guests cannot use rules' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:role) { 'guest' }

        run_test!
      end

      response '404', 'rule not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:id) { SecureRandom.uuid }

        run_test!
      end
    end
  end

  path '/api/v1/rules/{id}/apply' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Rule ID'

    let(:id) { coffee_rule.id }

    post 'Switch a rule on and run it' do
      tags 'Rules'
      description 'The active rules above it run first. The rule also changes values that were set by hand. See rule_runs for the result.'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '202', 'run queued' do
        schema '$ref' => '#/components/schemas/SuccessMessage'

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '403', 'guests cannot change rules' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:role) { 'guest' }

        run_test!
      end

      response '404', 'rule not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:id) { SecureRandom.uuid }

        run_test!
      end
    end
  end

  path '/api/v1/rules/confirm_all' do
    get 'Preview what running all rules would touch' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'run previewed' do
        schema type: :object,
               required: %w[data],
               properties: {
                 data: {
                   type: :object,
                   required: %w[rules_count match_count ai_estimate],
                   properties: {
                     rules_count: { type: :integer },
                     match_count: { type: :integer, description: 'Transactions that at least one rule matches' },
                     ai_estimate: { '$ref' => '#/components/schemas/RuleAiEstimate' }
                   }
                 }
               }

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '403', 'guests cannot use rules' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:role) { 'guest' }

        run_test!
      end
    end
  end

  path '/api/v1/rules/apply_all' do
    post 'Run all rules' do
      tags 'Rules'
      description 'Includes rules that are off. They also change values that were set by hand.'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '202', 'run queued' do
        schema '$ref' => '#/components/schemas/SuccessMessage'

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '403', 'guests cannot change rules' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:role) { 'guest' }

        run_test!
      end
    end
  end

  path '/api/v1/rules/clear_ai_cache' do
    post 'Let AI rules process all transactions again' do
      tags 'Rules'
      description 'May cause costs at the AI provider.'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '202', 'reset queued' do
        schema '$ref' => '#/components/schemas/SuccessMessage'

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end

      response '403', 'guests cannot change rules' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:role) { 'guest' }

        run_test!
      end
    end
  end
end
