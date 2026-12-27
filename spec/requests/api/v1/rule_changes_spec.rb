# frozen_string_literal: true

require 'swagger_helper'

RSpec.describe 'API V1 Rule Changes', type: :request do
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

  path '/api/v1/rules' do
    post 'Create a rule' do
      tags 'Rules'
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

      response '201', 'rule created' do
        schema '$ref' => '#/components/schemas/RuleSaved'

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

      response '422', 'invalid rule' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { rule: { conditions: [ { condition_type: 'transaction_name', operator: '>', value: 'tea' } ] } } }

        run_test!
      end
    end
  end

  path '/api/v1/rules/{id}' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Rule ID'

    let(:id) { coffee_rule.id }

    patch 'Update a rule' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[rule],
        properties: { rule: { '$ref' => '#/components/schemas/RuleDefinition' } }
      }

      let(:definition_version) { coffee_rule.definition_version }
      let(:body) do
        { rule: { name: 'Espresso', actions: [ { action_type: 'set_transaction_name', value: 'Espresso' } ], definition_version: definition_version } }
      end

      response '200', 'rule updated' do
        schema '$ref' => '#/components/schemas/RuleSaved'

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

      response '409', 'conditions or actions changed meanwhile' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:definition_version) { 'outdated' }

        run_test!
      end

      response '422', 'invalid rule' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { rule: { conditions: [ { condition_type: 'transaction_name', operator: '>', value: 'tea' } ], definition_version: definition_version } } }

        run_test!
      end
    end

    delete 'Delete a rule' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '204', 'rule deleted' do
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

  path '/api/v1/rules/destroy_all' do
    delete 'Delete all rules and their groups' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '204', 'rules deleted' do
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
