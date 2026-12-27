# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Classifier rules", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "classifier-rules-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/classifier_rules" do
    get "List the switches of the classifier" do
      tags "AI Settings"
      description "Whether the classifier and the merchant matcher run. Requires read scope and the admin role."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"

      response "200", "switches" do
        schema "$ref" => "#/components/schemas/ClassifierRules"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "read scope and admin role required" do
        let(:scopes) { %w[] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/classifier_rules/{id}" do
    parameter name: :id, in: :path, schema: { type: :string, enum: Family::CLASSIFIER_ACTION_TYPES }
    let(:id) { "bayes_categorize" }

    patch "Switch the classifier or the matcher" do
      tags "AI Settings"
      description "Switches its rule. When the rule was deleted, switching on answers 409 until add_missing_rule is true. Requires write scope and the admin role."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[active],
        properties: {
          active: { type: :boolean },
          add_missing_rule: { type: :boolean }
        }
      }
      let(:body) { { active: true, add_missing_rule: true } }

      response "200", "changed switch" do
        schema "$ref" => "#/components/schemas/ClassifierRule"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope and admin role required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "not found" do
        let(:id) { "missing" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "409", "the rule was deleted" do
        before { family.classifier_rules("bayes_categorize").destroy_all }
        let(:body) { { active: true } }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "422", "active is missing or no switch value" do
        let(:body) { {} }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end
end
