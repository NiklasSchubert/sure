# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Setting choices", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "setting-choices-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/setting_choices" do
    get "List the choices of the settings" do
      tags "Family Settings"
      description "What the forms for the settings of user and household offer: languages, time zones, countries, date formats, currencies and account orders. Requires read scope."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :locale, in: :query, required: false, schema: { type: :string }, description: "Language of the labels"

      response "200", "choices" do
        schema "$ref" => "#/components/schemas/SettingChoices"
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
