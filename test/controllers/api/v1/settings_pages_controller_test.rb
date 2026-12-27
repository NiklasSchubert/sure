# frozen_string_literal: true

require "test_helper"

class Api::V1::SettingsPagesControllerTest < ActionDispatch::IntegrationTest
  include SettingsApiTestHelper

  EVERYONE = %w[security guides whats_new feedback].freeze
  ADMIN = %w[bank_sync ai_prompts classifier llm_usage api_keys mcp].freeze
  SUPER_ADMIN = %w[users sso_providers system_health background_jobs debug].freeze

  test "lists for each role what it may open on a hosted server" do
    Rails.configuration.stubs(:app_mode).returns("managed".inquiry)
    Family.any_instance.stubs(:can_manage_subscription?).returns(true)

    assert_pages [ *EVERYONE, "payment" ], @member
    assert_pages [ *EVERYONE, "payment" ], @guest
    assert_pages [ *EVERYONE, "payment", *ADMIN ], @admin
  end

  test "lists for each role what it may open on a self-hosted server" do
    self_host

    assert_pages EVERYONE, @member
    assert_pages EVERYONE, @guest
    assert_pages [ *EVERYONE, *ADMIN, "self_hosting" ], @admin
    assert_pages [ *EVERYONE, *ADMIN, "self_hosting", *SUPER_ADMIN ], @super_admin
  end

  test "lists nothing that the web's navigation hides" do
    self_host

    [ @member, @admin, @super_admin ].each do |user|
      sign_in user
      get settings_preferences_path
      links_on_the_web = css_select("a").pluck("href")

      pages_for(user).each { |page| assert_includes links_on_the_web, page["path"] }
    end
  end

  test "names the pages in the language asked for" do
    get "/api/v1/settings_pages", headers: key_headers(@member, "read"), params: { locale: "de" }

    assert_includes response.parsed_body["settings_pages"].pluck("label"), "Anleitungen"
  end

  private

    def pages_for(user)
      get "/api/v1/settings_pages", headers: key_headers(user, "read")
      assert_response :success
      response.parsed_body["settings_pages"]
    end

    def assert_pages(expected, user)
      assert_equal expected.sort, pages_for(user).pluck("key").sort
    end
end
