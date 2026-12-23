# frozen_string_literal: true

require "test_helper"

class Api::V1::AcceptLanguageTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @user.api_keys.active.destroy_all
    @headers = api_headers(create_api_key(@user, scopes: [ "read_write" ]))
    @category = @user.family.categories.create!(name: "Accept language", color: "#6172F3")
  end

  test "an error follows Accept-Language and is English without it" do
    clear_name
    english = response.parsed_body["message"]

    clear_name "Accept-Language" => "de"
    assert_response :unprocessable_entity
    german = response.parsed_body["message"]

    assert_match(/can't be blank/, english)
    assert_match(/muss ausgefüllt werden/, german)
  end

  test "Accept-Language of the API does not become the user's language on the web" do
    @user.update!(locale: nil)

    clear_name "Accept-Language" => "de"

    assert_nil @user.reload.locale
  end

  private

    def clear_name(extra_headers = {})
      patch api_v1_category_url(@category),
            params: { category: { name: "" } },
            headers: @headers.merge(extra_headers)
    end

    def create_api_key(user, scopes:)
      api_key = ApiKey.create!(user: user, name: "Test key", scopes: scopes, source: "web",
                               display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end
end
