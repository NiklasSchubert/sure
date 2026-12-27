# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Family members", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "family-members-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/family_members" do
    get "List the members of the household" do
      tags "Family"
      description "Not for guests. Requires read scope. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "200", "members" do
        schema "$ref" => "#/components/schemas/FamilyMembers"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "read scope and the mobile app's own sign-in required, API keys are refused" do
        let(:scopes) { %w[] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/family_members/{id}" do
    delete "Remove a member from the household" do
      tags "Family"
      description "Deletes the user. Requires write scope and an admin. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :id, in: :path, schema: { type: :string, format: :uuid }, required: true, description: "The member"
      let(:id) { SecureRandom.uuid }

      response "204", "removed" do
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "404", "no member of the household" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "422", "cannot_remove_self, member_owns_other_family_data or member_removal_failed" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope, an admin and the mobile app's own sign-in required, API keys are refused" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/family_invitations" do
    get "List pending invitations" do
      tags "Family"
      description "Not for guests. Requires read scope. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "200", "pending invitations and the roles to offer" do
        schema "$ref" => "#/components/schemas/FamilyInvitations"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "read scope and the mobile app's own sign-in required, API keys are refused" do
        let(:scopes) { %w[] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end

    post "Invite people to the household" do
      tags "Family"
      description "Sends a mail to each address, except on a self-hosted server, where the link has to be passed on. Requires write scope and an admin. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[emails role],
        properties: {
          emails: { type: :string, description: "Up to 50 addresses, separated by commas, semicolons or white space" },
          role: { type: :string, enum: Invitation::ROLES, description: "Admins can only be invited one at a time" }
        }
      }
      let(:body) { { emails: "new-member@example.com", role: "member" } }

      response "200", "what became of each address" do
        schema "$ref" => "#/components/schemas/FamilyInvitationResults"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "422", "no address, too many, or a role that is not possible" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope, an admin and the mobile app's own sign-in required, API keys are refused" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/family_invitations/{id}" do
    delete "Cancel an invitation" do
      tags "Family"
      description "Requires write scope and an admin. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :id, in: :path, schema: { type: :string, format: :uuid }, required: true, description: "The invitation"
      let(:id) { SecureRandom.uuid }

      response "204", "cancelled" do
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "404", "no invitation of the household" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope, an admin and the mobile app's own sign-in required, API keys are refused" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end
end
