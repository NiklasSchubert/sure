# frozen_string_literal: true

require "test_helper"

class Api::V1::SecuritySearchesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @user = users(:family_admin)
    @api_key = create_api_key(@user, "read")
  end

  test "answers with what the providers found, ready for a new trade" do
    found = Security.new(
      ticker: "SAP", name: "SAP SE", exchange_operating_mic: "XETR", country_code: "DE",
      price_provider: "yahoo_finance", search_currency: "EUR", search_isin: "DE0007164600"
    )
    Security.stubs(:providers).returns([ mock ])
    Security.expects(:search_provider).with("SAP", country_code: @user.family.country.presence).returns([ found ])

    search(" SAP ")
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal true, body["provider_available"]
    assert_equal(
      { "id" => "SAP|XETR|yahoo_finance", "ticker" => "SAP", "name" => "SAP SE", "currency" => "EUR", "isin" => "DE0007164600", "price_provider" => "yahoo_finance" },
      body["securities"].sole.except("exchange_name")
    )
    assert body["securities"].sole["exchange_name"].present?
  end

  test "says when there is no provider to ask" do
    Security.stubs(:providers).returns([])

    search("SAP")
    assert_equal({ "provider_available" => false, "securities" => [] }, JSON.parse(response.body))
  end

  test "asks nobody without a usable query" do
    Security.expects(:search_provider).never

    [ nil, " ", "a" * 101 ].each do |query|
      search(query)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "requires authentication" do
    Security.expects(:search_provider).never

    get "/api/v1/security_search", params: { q: "SAP" }
    assert_response :unauthorized
  end

  private

    def search(query)
      get "/api/v1/security_search", params: { q: query }.compact, headers: api_headers(@api_key)
    end
end
