# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Instance settings", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "instance-settings-api@example.com", password: "password123", role: "super_admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  before { allow(Rails.application.config).to receive(:app_mode).and_return("self_hosted".inquiry) }

  path "/api/v1/instance_settings" do
    get "List the self-hosting settings" do
      tags "Instance Settings"
      description "The groups of settings this user may change. Requires read scope and the admin role on a self-hosted server."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"

      response "200", "settings" do
        schema "$ref" => "#/components/schemas/InstanceSettings"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "read scope, admin role and a self-hosted server required" do
        let(:scopes) { %w[] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/instance_settings/{group}" do
    parameter name: :group, in: :path, schema: { type: :string, enum: InstanceSettings::GROUPS }
    let(:group) { "sync" }

    get "Show a group of the self-hosting settings" do
      tags "Instance Settings"
      description "Its settings, described as a form. Secrets are left out; present says whether one is set. Requires read scope and the admin role on a self-hosted server."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"

      response "200", "group" do
        schema "$ref" => "#/components/schemas/InstanceSettingGroup"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "read scope, admin role and a self-hosted server required" do
        let(:scopes) { %w[] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "not found" do
        let(:group) { "missing" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end

    patch "Change a self-hosting setting" do
      tags "Instance Settings"
      description "Takes one field and answers with its whole group, as one setting can show or hide others. An empty text clears a field, but leaves a secret as it is. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[setting],
        properties: {
          setting: { type: :object, minProperties: 1, maxProperties: 1, additionalProperties: true, description: "The key of the field and its new value" }
        }
      }
      let(:body) { { setting: { page_cache_days: 9 } } }

      response "200", "changed group" do
        schema "$ref" => "#/components/schemas/InstanceSettingChange"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope, admin role and the mobile app's own sign-in required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "not found" do
        let(:group) { "missing" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "422", "value refused or fixed by an environment variable" do
        let(:body) { {} }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end
    end
  end

  path "/api/v1/instance_settings/{group}/secrets/{key}" do
    parameter name: :group, in: :path, schema: { type: :string, enum: InstanceSettings::GROUPS }
    let(:group) { "market_data" }
    parameter name: :key, in: :path, schema: { type: :string }
    let(:key) { "twelve_data_api_key" }

    delete "Remove a stored secret" do
      tags "Instance Settings"
      description "Requires write scope and the admin role on a self-hosted server. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"

      response "200", "changed group" do
        schema "$ref" => "#/components/schemas/InstanceSettingChange"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope, admin role and the mobile app's own sign-in required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "not found" do
        let(:key) { "missing" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "422", "fixed by an environment variable" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end
    end
  end

  path "/api/v1/instance_settings/{group}/actions/{key}" do
    parameter name: :group, in: :path, schema: { type: :string, enum: InstanceSettings::GROUPS }
    let(:group) { "maintenance" }
    parameter name: :key, in: :path, schema: { type: :string }
    let(:key) { "clear_cache" }

    post "Run an action of the self-hosting settings" do
      tags "Instance Settings"
      description "Runs one of the actions listed with the group, such as clearing the cache. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"

      response "200", "done or started" do
        schema "$ref" => "#/components/schemas/InstanceSettingChange"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope, admin role and the mobile app's own sign-in required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "not found" do
        let(:key) { "missing" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "422", "could not be started" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end
    end
  end
end
