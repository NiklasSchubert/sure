# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 AI prompts", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "ai-prompts-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/ai_prompts" do
    get "List the AI prompts" do
      tags "AI Settings"
      description "The texts the household sends to its AI provider, and their defaults. Requires read scope and the admin role."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"

      response "200", "prompts" do
        schema "$ref" => "#/components/schemas/AiPrompts"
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

  path "/api/v1/ai_prompts/{key}" do
    parameter name: :key, in: :path, schema: { type: :string, enum: Family::AiPromptable::KEYS }
    let(:key) { "chat_system" }

    patch "Change an AI prompt" do
      tags "AI Settings"
      description "An empty text, or the default itself, brings the default back. Requires write scope and the admin role. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[text],
        properties: {
          text: { type: :string, maxLength: Family::AiPromptable::MAX_LENGTH }
        }
      }
      let(:body) { { text: "Be brief" } }

      response "200", "changed prompt" do
        schema "$ref" => "#/components/schemas/AiPrompt"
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

      response "422", "text missing or too long" do
        let(:body) { {} }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end
    end
  end
end
