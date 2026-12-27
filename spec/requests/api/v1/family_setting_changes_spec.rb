# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Family setting changes", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "family-setting-changes-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/family_settings" do
    patch "Change household settings" do
      tags "Family Settings"
      description "Changes the fields sent and keeps the others. changeable_fields of the household settings lists what the signed-in user may change: some fields need the admin role, some preview access as well. Requires write scope."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[family],
        properties: {
          family: {
            type: :object,
            properties: {
              name: { type: :string },
              currency: { type: :string },
              country: { type: :string },
              date_format: { type: :string },
              timezone: { type: :string },
              locale: { type: :string },
              month_start_day: { type: :integer, minimum: 1, maximum: 28 },
              moniker: { type: :string, enum: Family::MONIKERS },
              default_account_sharing: { type: :string, enum: Family::SHARING_DEFAULTS },
              enabled_currencies: { type: :array, items: { type: :string } },
              investment_contributions_as_spending: { type: :boolean },
              auto_generate_transaction_names: { type: :boolean },
              personal_budgets: { type: :boolean },
              household_budget_enabled: { type: :boolean },
              manual_reconciliation: { type: :boolean }
            }
          }
        }
      }
      let(:body) { { family: { name: "Our home" } } }

      response "200", "changed settings" do
        schema "$ref" => "#/components/schemas/FamilySettings"
        run_test!
      end

      response "400", "no known field sent" do
        let(:body) { {} }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope, admin role or preview features required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "422", "value not offered" do
        let(:body) { { family: { currency: "XYZ" } } }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end
end
