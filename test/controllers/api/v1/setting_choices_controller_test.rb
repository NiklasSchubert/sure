# frozen_string_literal: true

require "test_helper"

class Api::V1::SettingChoicesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @user = users(:family_member)
    @key = create_api_key(@user, "read")
  end

  test "lists what the web's forms offer" do
    @user.family.update!(timezone: "US/Pacific")

    get api_v1_setting_choices_url, headers: api_headers(@key)

    assert_response :success
    choices = response.parsed_body
    assert_equal %w[account_orders countries currencies date_formats languages timezones], choices.keys.sort
    assert_includes choices["currencies"], { "value" => "EUR", "label" => "Euro" }
    assert_includes choices["date_formats"], { "value" => "%d.%m.%Y", "label" => "DD.MM.YYYY" }
    assert_includes choices["languages"], { "value" => "de", "label" => "German (de)" }
    assert_equal AccountOrder::ORDERS.keys, choices["account_orders"].pluck("value")
    # A saved name outside of the list stays a choice
    assert_includes choices["timezones"].pluck("value"), "US/Pacific"
  end

  test "words the choices in the language asked for" do
    get api_v1_setting_choices_url(locale: "de"), headers: api_headers(@key)

    choices = response.parsed_body
    assert_includes choices["account_orders"], { "value" => "manual", "label" => "Manuell (per Ziehen sortieren)" }
  end

  test "needs a key with the read scope" do
    get api_v1_setting_choices_url
    assert_response :unauthorized

    key = ApiKey.new(user: @user, name: "No scope", scopes: [], source: "mobile", display_key: "none_#{SecureRandom.hex(8)}")
    key.save!(validate: false)
    get api_v1_setting_choices_url, headers: api_headers(key)
    assert_api_error :forbidden, "insufficient_scope"
  end

  private

    def api_headers(key)
      { "X-Api-Key" => key.plain_key }
    end
end
