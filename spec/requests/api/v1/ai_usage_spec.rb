# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 AI usage", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "ai-usage-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/ai_usage" do
    get "Show the AI usage and its cost" do
      tags "AI Settings"
      description "Calls, tokens and estimated cost in US dollars for a period, the last 30 days by default. Requires read scope and the admin role."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :start_date, in: :query, required: false, schema: { type: :string, format: :date }
      parameter name: :days, in: :query, required: false, schema: { type: :integer, minimum: 1, maximum: 3650, default: 30 }, description: "Days before end_date, unless start_date is given. The server takes today in the household's time zone."
      parameter name: :end_date, in: :query, required: false, schema: { type: :string, format: :date }

      response "200", "usage" do
        schema "$ref" => "#/components/schemas/AiUsage"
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

      response "422", "impossible period" do
        let(:start_date) { "2026-02-02" }
        let(:end_date) { "2026-02-01" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end
end
