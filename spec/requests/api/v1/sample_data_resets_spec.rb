# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Sample data reset", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "sample-data-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/users/reset/sample_data" do
    post "Reset the household and load sample data" do
      tags "Users"
      description "Deletes all financial data like DELETE /api/v1/users/reset, then fills the household with sample data. Runs in the background. Requires write scope and an admin."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "202", "reset queued" do
        schema "$ref" => "#/components/schemas/SampleDataResetResponse"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope and an admin required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end
end
