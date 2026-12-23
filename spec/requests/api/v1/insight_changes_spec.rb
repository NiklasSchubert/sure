# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Insight changes", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(
      email: "insight-changes-api@example.com",
      password: "password123",
      preferences: { "preview_features_enabled" => true }
    )
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.create!(user: user, name: "API Docs Key", key: key, scopes: scopes, source: "web")
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/insights/{id}/unacknowledge" do
    patch "Undo the acknowledgement of an insight" do
      tags "Insights"
      description "Returns an acknowledged insight to the feed as read. An insight that is not acknowledged, such as one that expired meanwhile, stays as it is. Requires read_write scope and preview access."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :id, in: :path, schema: { type: :string, format: :uuid }, required: true
      let(:id) do
        family.insights.create!(
          insight_type: "idle_cash", priority: "medium", status: "acknowledged",
          title: "Idle cash", body: "Review available cash.",
          generated_at: Time.current, dedup_key: "api-docs-undo"
        ).id
      end

      response "204", "acknowledgement undone" do
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope, member access or preview features required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "insight not found or not visible to the family" do
        let(:id) { SecureRandom.uuid }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/insights/refresh" do
    post "Generate insights now" do
      tags "Insights"
      description "Queues the nightly generation for the family. The feed changes once the job has run, usually within a minute; each insight it confirms gets a new generated_at. Requires read_write scope and preview access."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "202", "generation queued" do
        schema "$ref" => "#/components/schemas/SuccessMessage"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope, member access or preview features required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end
end
