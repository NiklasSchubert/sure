# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Budget shares", type: :request do
  let(:family) { Family.create!(name: "API Family", personal_budgets: true) }
  let(:user) do
    family.users.create!(email: "budget-shares-api@example.com", password: "password123", role: "admin", preferences: { "preview_features_enabled" => true })
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }
  let!(:viewer) { family.users.create!(email: "budget-viewer-api@example.com", password: "password123") }

  path "/api/v1/budget_shares" do
    get "List who may see the personal budget" do
      tags "Budgets"
      description "Every other active member with the access to the signed-in user's personal budget. Requires read scope, preview access and personal budgets."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "200", "members and their access" do
        schema "$ref" => "#/components/schemas/BudgetSharePermissions"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "read scope, preview features and personal budgets required" do
        let(:scopes) { %w[] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/budget_shares/{id}" do
    patch "Give or take access to the personal budget" do
      tags "Budgets"
      description "Requires write scope, preview access and personal budgets."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :id, in: :path, schema: { type: :string, format: :uuid }, required: true, description: "The other member"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[permission],
        properties: {
          permission: { type: :string, enum: BudgetShare::PERMISSIONS, nullable: true, description: "Null takes the access away" }
        }
      }
      let(:id) { viewer.id }
      let(:body) { { permission: "read_only" } }

      response "200", "changed access" do
        schema "$ref" => "#/components/schemas/BudgetSharePermission"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope, preview features and personal budgets required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "no other active member of the family" do
        let(:id) { SecureRandom.uuid }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "422", "unknown permission" do
        let(:body) { { permission: "owner" } }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end
end
