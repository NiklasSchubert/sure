# frozen_string_literal: true

require "test_helper"

class Api::V1::ExchangeRatesControllerTest < ActionDispatch::IntegrationTest
  include TransferApiTestHelper

  setup do
    @user = users(:family_admin)
  end

  test "requires authentication" do
    get api_v1_exchange_rate_url(from: "EUR", to: "USD")

    assert_response :unauthorized
  end

  test "answers with the rate as an exact decimal" do
    ExchangeRate.create!(from_currency: "GBP", to_currency: "SEK", date: "2026-03-02", rate: "12.3456")

    find_rate(from: "gbp", to: "SEK", date: "2026-03-02")

    assert_response :success
    assert_equal({ "from" => "GBP", "to" => "SEK", "date" => "2026-03-02", "rate" => "12.3456" }, response_json)
  end

  test "is one between equal currencies" do
    find_rate(from: "EUR", to: "EUR")

    assert_equal "1.0", response_json["rate"]
  end

  test "says when there is no rate, also when the provider fails" do
    ExchangeRate.stubs(:find_or_fetch_rate).returns(nil).then.raises(StandardError, "provider down")

    2.times do
      find_rate(from: "GBP", to: "SEK")
      assert_response :not_found
      assert_equal "exchange_rate_unavailable", response_json["error"]
    end
  end

  test "refuses unknown currencies and malformed dates" do
    [ {}, { from: "EUR" }, { from: "EUR", to: "XXQ" }, { from: [ "EUR" ], to: "USD" }, { from: "EUR", to: "USD", date: "2026-3" } ].each do |query|
      find_rate(**query)
      assert_response :unprocessable_entity, query.inspect
    end
  end

  private

    def find_rate(**query)
      get api_v1_exchange_rate_url(query), headers: headers_for(@user, scope: "read")
    end
end
