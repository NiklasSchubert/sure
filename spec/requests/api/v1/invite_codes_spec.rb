# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Invite codes", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "invite-codes-api@example.com", password: "password123", role: "super_admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/invite_codes" do
    get "List the invite codes" do
      tags "Instance Settings"
      description "Codes that let someone sign up. Requires read scope and a super admin on a self-hosted server. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "200", "codes" do
        schema "$ref" => "#/components/schemas/InviteCodes"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "super admin role, a self-hosted server and the mobile app's own sign-in required" do
        let(:scopes) { %w[] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end

    post "Create an invite code" do
      tags "Instance Settings"
      description "Requires write scope and a super admin on a self-hosted server. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "201", "new code" do
        schema "$ref" => "#/components/schemas/InviteCode"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "super admin role, a self-hosted server and the mobile app's own sign-in required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/invite_codes/{id}" do
    parameter name: :id, in: :path, schema: { type: :string, format: :uuid }
    let(:id) { InviteCode.create!.id }

    delete "Delete an invite code" do
      tags "Instance Settings"
      description "Requires write scope and a super admin on a self-hosted server. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "204", "deleted" do
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "super admin role, a self-hosted server and the mobile app's own sign-in required" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "404", "not found" do
        let(:id) { SecureRandom.uuid }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end
    end
  end
end
