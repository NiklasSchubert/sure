# frozen_string_literal: true

require 'swagger_helper'

RSpec.describe 'API V1 Rule Layout', type: :request do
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

  path '/api/v1/rule_layout' do
    get 'List rules with their groups in run order' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'rules listed' do
        schema '$ref' => '#/components/schemas/RuleLayout'

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { nil }

        run_test!
      end
    end

    patch 'Change the order of groups and rules without a group' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[items],
        properties: { items: { type: :array, description: 'The key of every item, in the new order', items: { type: :string } } }
      }

      let(:body) { { items: Rule::Layout.new(family).items.map(&:key).reverse } }

      response '200', 'order changed' do
        schema '$ref' => '#/components/schemas/RuleLayout'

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

      response '422', 'the rules changed meanwhile' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { items: [ 'rule:unknown' ] } }

        run_test!
      end
    end
  end
end
