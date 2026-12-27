# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Provider connection changes", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "provider-connection-changes-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/provider_connections/{provider_connection_id}/sync" do
    parameter name: :provider_connection_id, in: :path, schema: { type: :string, format: :uuid }
    parameter name: :provider_type, in: :query, required: true, schema: { type: :string }, description: "provider_type of the connection, as every provider has ids of its own"
    let(:connection) { family.mercury_items.create!(name: "Bank", token: "docs-token") }
    let(:provider_connection_id) { connection.id }
    let(:provider_type) { "MercuryItem" }

    post "Sync a connection now" do
      tags "Provider Connections"
      description "Starts a sync unless one runs already. can_sync of the connection says whether it works outside of the browser. Requires write scope and an admin, or the member who owns the connection where the provider allows that."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "202", "started" do
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope and the right to manage the connection required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "not found" do
        let(:provider_connection_id) { SecureRandom.uuid }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "409", "needs a login in the browser" do
        let(:connection) { family.trade_republic_items.create!(name: "Broker", phone_number: "+491700000000") }
        let(:provider_type) { "TradeRepublicItem" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/provider_connections/{provider_connection_id}/sync_schedule" do
    parameter name: :provider_connection_id, in: :path, schema: { type: :string, format: :uuid }
    parameter name: :provider_type, in: :query, required: true, schema: { type: :string }, description: "provider_type of the connection, as every provider has ids of its own"
    let(:connection) { family.mercury_items.create!(name: "Bank", token: "docs-token") }
    let(:provider_connection_id) { connection.id }
    let(:provider_type) { "MercuryItem" }

    patch "Change how often a connection syncs" do
      tags "Provider Connections"
      description "Null leaves only the usual sync. Same rights as for syncing."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[interval_minutes],
        properties: {
          interval_minutes: { type: :integer, enum: SyncSchedule::INTERVALS, nullable: true }
        }
      }
      let(:body) { { interval_minutes: 60 } }

      response "200", "schedule" do
        schema "$ref" => "#/components/schemas/ProviderConnectionSchedule"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope and the right to manage the connection required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "not found" do
        let(:provider_connection_id) { SecureRandom.uuid }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "422", "interval not offered" do
        let(:body) { { interval_minutes: 7 } }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/syncs/{id}/cancel" do
    parameter name: :id, in: :path, schema: { type: :string, format: :uuid }
    let(:id) { family.syncs.create!(status: "syncing", syncing_at: Time.current).id }

    post "Cancel a sync" do
      tags "Syncs"
      description "Stops a running sync at its next step. Syncs of bank connections need the admin role. Requires write scope."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"

      response "202", "cancelling" do
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "not found" do
        let(:id) { SecureRandom.uuid }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "409", "already finished" do
        let(:id) { family.syncs.create!(status: "completed", completed_at: Time.current).id }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end
end
