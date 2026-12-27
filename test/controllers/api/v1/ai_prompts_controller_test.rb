# frozen_string_literal: true

require "test_helper"

class Api::V1::AiPromptsControllerTest < ActionDispatch::IntegrationTest
  include SettingsApiTestHelper

  test "lists every prompt with its default" do
    @family.update!(ai_prompt_chat_system: "Be brief")

    get "/api/v1/ai_prompts", headers: key_headers(@admin, "read"), params: { locale: "de" }

    assert_response :success
    prompts = response.parsed_body["prompts"].index_by { |prompt| prompt["key"] }
    assert_equal Family::AiPromptable::KEYS.map(&:to_s), prompts.keys
    assert_equal [ "Be brief", true ], prompts["chat_system"].values_at("text", "custom")
    assert_equal @family.ai_prompt_default(:chat_system), prompts["chat_system"]["default_text"]
    assert_equal [ prompts["merchant_openai"]["default_text"], false, "OpenAI" ], prompts["merchant_openai"].values_at("text", "custom", "provider")
    assert_equal I18n.t("settings.ai_prompts.show.merchant_detector.title", locale: :de), prompts["merchant_openai"]["title"]
  end

  test "changes one prompt and leaves the others" do
    @family.update!(ai_prompt_merchant_openai: "Keep me")

    change @admin, "chat_system", "Be brief"

    assert_response :success
    assert_equal [ "Be brief", true ], response.parsed_body.values_at("text", "custom")
    assert_equal({ "merchant_openai" => "Keep me", "chat_system" => "Be brief" }, @family.reload.ai_prompt_overrides)
  end

  test "an empty text and the default itself bring the default back" do
    [ "", "#{@family.ai_prompt_default(:chat_system)}\n" ].each do |text|
      @family.update!(ai_prompt_chat_system: "Be brief")

      change @admin, "chat_system", text

      assert_response :success
      assert_equal [ @family.ai_prompt_default(:chat_system), false ], response.parsed_body.values_at("text", "custom")
      assert_empty @family.reload.ai_prompt_overrides
    end
  end

  test "warns when the answer format is gone" do
    Family::AiPromptable.stubs(:custom_openai_provider?).returns(true)

    change @admin, "categorizer_openai", "Pick a category"
    assert_includes response.parsed_body["warning"], "categorizations"

    change @admin, "categorizer_openai", "Answer with categorizations"
    assert_nil response.parsed_body["warning"]
  end

  test "refuses unknown prompts and texts that do not fit" do
    change @admin, "something", "Be brief"
    assert_api_error :not_found, "record_not_found"

    [ "x" * (Family::AiPromptable::MAX_LENGTH + 1), nil, 5, { a: 1 } ].each do |text|
      change @admin, "chat_system", text
      assert_api_error :unprocessable_entity, "validation_failed"
    end
    assert_empty @family.reload.ai_prompt_overrides
  end

  test "is for admins in the mobile app" do
    [ @member, @guest ].each do |user|
      get "/api/v1/ai_prompts", headers: key_headers(user, "read")
      assert_api_error :forbidden, "forbidden"
      change user, "chat_system", "Be brief"
      assert_api_error :forbidden, "forbidden"
    end

    [ key_headers(@admin), other_client_headers(@admin) ].each do |headers|
      change @admin, "chat_system", "Be brief", headers: headers
      assert_api_error :forbidden, "app_sign_in_required"
    end
    change @admin, "chat_system", "Be brief", headers: app_headers(@admin, scopes: "read")
    assert_response :forbidden
    assert_empty @family.reload.ai_prompt_overrides
  end

  private

    def change(user, key, text, headers: app_headers(user))
      patch "/api/v1/ai_prompts/#{key}", params: { text: text }, headers: headers, as: :json
    end
end
