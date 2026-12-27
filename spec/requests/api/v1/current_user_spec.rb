# frozen_string_literal: true

require "swagger_helper"

RSpec.describe "API V1 Current user", type: :request do
  let(:family) { Family.create!(name: "API Family") }
  let(:user) do
    family.users.create!(email: "current-user-api@example.com", password: "password123", role: "admin")
  end
  let(:scopes) { %w[read_write] }
  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.new(user: user, name: "API Docs Key", key: key, display_key: key, scopes: scopes, source: "web").tap { |new_key| new_key.save!(validate: false) }
  end
  let(:"X-Api-Key") { api_key.plain_key }
  let(:picture) { Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/profile_image.png"), "image/png", true) }

  path "/api/v1/users/me" do
    get "Show the signed-in user" do
      tags "Users"
      description "Profile and preferences of the signed-in user, and which of them this user may change. Requires read scope."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "200", "profile and preferences" do
        schema "$ref" => "#/components/schemas/CurrentUser"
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

    patch "Change the signed-in user" do
      tags "Users"
      description "Changes the fields sent and keeps the others. The choices for locale and default_account_order come from setting_choices. Email address and picture have endpoints of their own. Requires write scope."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[user],
        properties: {
          user: {
            type: :object,
            properties: {
              first_name: { type: :string },
              last_name: { type: :string },
              locale: { type: :string, nullable: true, description: "Null for the language of the browser" },
              default_account_order: { type: :string },
              show_split_grouped: { type: :boolean },
              show_balance_updates: { type: :boolean },
              rule_prompts_disabled: { type: :boolean },
              preview_features_enabled: { type: :boolean },
              ai_enabled: { type: :boolean }
            }
          }
        }
      }
      let(:body) { { user: { first_name: "Ada" } } }

      response "200", "changed user" do
        schema "$ref" => "#/components/schemas/CurrentUser"
        run_test!
      end

      response "400", "no known field sent" do
        let(:body) { {} }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "401", "authentication required" do
        let(:"X-Api-Key") { "invalid-api-key" }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "403", "write scope required, guest changing ai_enabled, or AI unavailable" do
        let(:scopes) { %w[read] }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end

      response "422", "value not offered" do
        let(:body) { { user: { locale: "xx" } } }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end
  end

  path "/api/v1/users/me/picture" do
    get "Show the picture of the signed-in user" do
      tags "Users"
      description "The picture as a small WebP image. Requires read scope."
      security [ { apiKeyAuth: [] } ]
      produces "image/webp"
      before { user.update!(profile_image: picture) }

      response "200", "picture" do
        metadata[:response][:content] = { "image/webp" => { schema: { type: :string, format: :binary } } }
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

      response "404", "no picture" do
        before { user.profile_image.purge }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end

    post "Set the picture of the signed-in user" do
      tags "Users"
      description "Replaces the picture with a JPEG or PNG file of at most 10 MB. Requires write scope."
      security [ { apiKeyAuth: [] } ]
      consumes "multipart/form-data"
      produces "application/json"
      parameter name: :file, in: :formData, required: true, description: "Picture", schema: {
        type: :object,
        required: %w[file],
        properties: { file: { type: :string, format: :binary } }
      }
      let(:file) { picture }

      response "200", "changed user" do
        schema "$ref" => "#/components/schemas/CurrentUser"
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

      response "422", "no usable picture" do
        let(:file) { Rack::Test::UploadedFile.new(StringIO.new("text"), "text/plain", original_filename: "picture.txt") }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test!
      end
    end

    delete "Remove the picture of the signed-in user" do
      tags "Users"
      description "Does nothing when there is none. Requires write scope."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"

      response "200", "changed user" do
        schema "$ref" => "#/components/schemas/CurrentUser"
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
    end
  end

  path "/api/v1/users/me/email_change" do
    post "Change the email address of the signed-in user" do
      tags "Users"
      description "Sends a link to the new address and shows it as unconfirmed_email until the link was opened. A self-hosted server that asks for no confirmation changes the address at once. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      consumes "application/json"
      produces "application/json"
      parameter name: :body, in: :body, required: true, schema: {
        type: :object,
        required: %w[email],
        properties: { email: { type: :string } }
      }
      let(:body) { { email: "new-address@example.com" } }

      response "200", "changed user" do
        schema "$ref" => "#/components/schemas/CurrentUser"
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

      response "422", "invalid, unchanged or taken address" do
        let(:body) { { email: "nobody" } }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end
    end
  end

  path "/api/v1/users/me/email_change/resend" do
    post "Send the confirmation of the new address again" do
      tags "Users"
      description "Requires an address that waits for its confirmation. Only for the sign-in of the mobile app: API keys and other OAuth clients get 403."
      security [ { apiKeyAuth: [] } ]
      produces "application/json"
      before { user.update!(unconfirmed_email: "new-address@example.com") }

      response "200", "sent again" do
        schema "$ref" => "#/components/schemas/CurrentUser"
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

      response "422", "no address waits for its confirmation" do
        before { user.update!(unconfirmed_email: nil) }
        schema "$ref" => "#/components/schemas/ErrorResponse"
        run_test! skip: "Documentation only; needs the sign-in of the mobile app, covered by Minitest"
      end
    end
  end
end
