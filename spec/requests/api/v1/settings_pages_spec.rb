# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Settings pages", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "settings-pages-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/settings_pages" do
    get "List the settings pages of the web" do
      tags "Settings"
      description "The pages the signed-in user may open in the browser, with the labels of the web. Requires read scope."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the texts"

      response "200", "pages" do
        schema "$ref" => "#/components/schemas/SettingsPages"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "read scope required" do
        let(:scopes) { %w[] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end
end
