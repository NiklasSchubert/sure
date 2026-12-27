# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Current user security", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "user-security-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }

  path "/api/v1/users/me/security" do
    get "Show how the signed-in user signs in" do
      tags "Users"
      description "Password, two-factor sign-in and connected SSO accounts, without any secret. Requires read scope. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "200", "ways to sign in" do
        schema "$ref" => "#/components/schemas/UserSecurity"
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

  path "/api/v1/users/me/password" do
    patch "Change the password of the signed-in user" do
      tags "Users"
      description "Ends every web session and revokes the tokens of every app, also the one in use. The answer has new tokens for the app that asked. API keys stay valid. At most 10 requests per minute. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[current_password password password_confirmation],
        properties: {
          current_password: { type: :string },
          password: { type: :string, minLength: 8 },
          password_confirmation: { type: :string }
        }
      }
      let(:body) { { current_password: "password123", password: "password456", password_confirmation: "password456" } }

      response "200", "new tokens" do
        schema "$ref" => "#/components/schemas/TokenPair"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "422", "wrong current password, or new password too short or not repeated" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "429", "too many requests" do
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope and the mobile app's own sign-in required, API keys are refused" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/users/me/two_factor/setup" do
    post "Prepare two-factor sign-in" do
      tags "Users"
      description "Returns the secret for an authenticator app. It takes effect once a code from it is confirmed. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "200", "secret to confirm" do
        schema "$ref" => "#/components/schemas/TwoFactorSetup"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "409", "on already" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope and the mobile app's own sign-in required, API keys are refused" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/users/me/two_factor/confirm" do
    post "Turn on two-factor sign-in" do
      tags "Users"
      description "Returns the backup codes, which cannot be read again. At most 10 requests per minute. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[password code],
        properties: {
          password: { type: :string },
          code: { type: :string, description: "Current code of the authenticator app" }
        }
      }
      let(:body) { { password: "password123", code: "123456" } }

      response "200", "backup codes" do
        schema "$ref" => "#/components/schemas/TwoFactorBackupCodes"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "409", "on already" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "422", "invalid_password, invalid_code or code_already_used; the secret stays the same" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "429", "too many requests" do
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope and the mobile app's own sign-in required, API keys are refused" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/users/me/two_factor/disable" do
    post "Turn off two-factor sign-in" do
      tags "Users"
      description "Removes the passkeys and security keys too. At most 10 requests per minute. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[password],
        properties: {
          password: { type: :string }
        }
      }
      let(:body) { { password: "password123" } }

      response "204", "turned off" do
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "422", "wrong password" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "429", "too many requests" do
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope and the mobile app's own sign-in required, API keys are refused" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/users/me/sso_identities/{id}" do
    delete "Disconnect an SSO account" do
      tags "Users"
      description "Requires write scope. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      parameter name: :id, in: :path, schema: { type: :string, format: :uuid }, required: true, description: "Id from the security endpoint"
      let(:id) { SecureRandom.uuid }

      response "204", "disconnected" do
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "404", "no SSO account of this user" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "422", "last way to sign in of a user without a password" do
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope and the mobile app's own sign-in required, API keys are refused" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end
end
