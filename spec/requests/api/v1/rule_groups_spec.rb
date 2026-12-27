# frozen_string_literal: true

require 'swagger_helper'

RSpec.describe 'API V1 Rule Groups', type: :request do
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

  let!(:group) { family.rule_groups.create!(name: 'Food') }

  path '/api/v1/rule_groups' do
    post 'Create a rule group' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[rule_group],
        properties: { rule_group: { type: :object, required: %w[name], properties: { name: { type: :string } } } }
      }

      let(:body) { { rule_group: { name: 'Travel' } } }

      response '201', 'group created' do
        schema '$ref' => '#/components/schemas/RuleGroup'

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

      response '422', 'name missing or taken' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { rule_group: { name: '' } } }

        run_test!
      end
    end
  end

  path '/api/v1/rule_groups/{id}' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Rule group ID'

    let(:id) { group.id }

    patch 'Rename a rule group' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[rule_group],
        properties: { rule_group: { type: :object, required: %w[name], properties: { name: { type: :string } } } }
      }

      let(:body) { { rule_group: { name: 'Travel' } } }

      response '200', 'group renamed' do
        schema '$ref' => '#/components/schemas/RuleGroup'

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

      response '404', 'group not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:id) { SecureRandom.uuid }

        run_test!
      end

      response '422', 'name missing or taken' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { rule_group: { name: '' } } }

        run_test!
      end
    end

    delete 'Delete a rule group and keep its rules' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '204', 'group deleted' do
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

      response '404', 'group not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:id) { SecureRandom.uuid }

        run_test!
      end
    end
  end

  path '/api/v1/rule_groups/{id}/reorder' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Rule group ID'

    let(:id) { group.id }

    patch 'Change the order of the rules in a group' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[rule_ids],
        properties: { rule_ids: { type: :array, description: 'Every rule of the group, in the new order', items: { type: :string, format: :uuid } } }
      }

      let!(:grouped_rule) do
        family.rules.build(resource_type: 'transaction', rule_group: group).tap do |rule|
          rule.actions.build(action_type: 'set_transaction_name', value: 'Coffee')
          rule.save!
        end
      end
      let(:body) { { rule_ids: [ grouped_rule.id ] } }

      response '204', 'order changed' do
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

      response '404', 'group not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:id) { SecureRandom.uuid }

        run_test!
      end

      response '422', 'the rules changed meanwhile' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { rule_ids: [ SecureRandom.uuid ] } }

        run_test!
      end
    end
  end

  path '/api/v1/rule_groups/{id}/activation' do
    parameter name: :id, in: :path, type: :string, required: true, description: 'Rule group ID'

    let(:id) { group.id }

    patch 'Switch all rules of a group on or off' do
      tags 'Rules'
      security [ { apiKeyAuth: [] } ]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[active],
        properties: { active: { type: :boolean } }
      }

      let(:body) { { active: true } }

      response '200', 'rules switched' do
        schema type: :object,
               required: %w[unchanged_rule_ids],
               properties: {
                 unchanged_rule_ids: {
                   type: :array,
                   description: 'Rules that could not be switched',
                   items: { type: :string, format: :uuid }
                 }
               }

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

      response '404', 'group not found' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:id) { SecureRandom.uuid }

        run_test!
      end

      response '422', 'active is missing' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:body) { { active: nil } }

        run_test!
      end
    end
  end
end
