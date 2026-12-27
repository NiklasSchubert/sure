# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountLogosControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @account = accounts(:depository)
    @api_key = create_api_key(users(:family_admin))
    @image = file_fixture("square-placeholder.png").binread
  end

  test "uploads, serves and removes a logo" do
    get_logo
    assert_response :not_found

    upload
    assert_response :success
    assert_equal true, JSON.parse(response.body).dig("logo", "removable")

    get_logo
    assert_response :success
    assert_equal "image/png", response.media_type
    assert_equal @image, response.body.b

    delete "/api/v1/accounts/#{@account.id}/logo", headers: api_headers(@api_key)
    assert_response :success
    assert_not @account.reload.logo.attached?
  end

  test "refuses a file that is no image, and no file at all" do
    upload(file: fixture_file_upload("test.txt", "text/plain"))
    assert_api_error :unprocessable_entity, "validation_failed"
    post "/api/v1/accounts/#{@account.id}/logo", headers: api_headers(@api_key), as: :json
    assert_api_error :unprocessable_entity, "validation_failed"
    assert_not @account.reload.logo.attached?
  end

  test "offers the icons found for the domain and applies the chosen one" do
    @account.update!(institution_domain: "example.com")
    icon = Account::LogoFetcher::Icon.new(
      key: "google", source: "google", name: nil, body: @image, size: 128, content_type: "image/png", extension: "png"
    )
    Account::LogoFetcher.any_instance.stubs(:candidates).returns([ icon ])
    Account::LogoFetcher.any_instance.stubs(:icon_for).with("google").returns(icon)
    Account::LogoFetcher.any_instance.stubs(:icon_for).with("yandex").returns(nil)

    get "/api/v1/accounts/#{@account.id}/logo/candidates", headers: api_headers(@api_key)
    candidate = JSON.parse(response.body)["candidates"].first
    assert_equal "google", candidate["choice"]
    assert candidate["image"].start_with?("data:image/png;base64,")

    choose("google")
    assert_response :success
    assert @account.reload.logo.attached?

    choose("yandex")
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "a property has none" do
    choose("google", account: accounts(:property))
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "only an owner or full control changes it" do
    %w[read_only read_write].each do |permission|
      upload(key: key_for_share(@account, permission))
      assert_api_error :forbidden, "forbidden"
    end
    upload(key: key_for_share(@account, "full_control"))
    assert_response :success
  end

  test "a read-only key and another family change nothing" do
    upload(key: create_api_key(users(:family_admin), "read", source: "mobile"))
    assert_api_error :forbidden, "insufficient_scope"
    upload(key: create_api_key(users(:empty)))
    assert_api_error :not_found, "not_found"
  end

  test "requires authentication" do
    get "/api/v1/accounts/#{@account.id}/logo"
    assert_response :unauthorized
  end

  private

    def upload(file: fixture_file_upload("square-placeholder.png", "image/png"), key: @api_key)
      post "/api/v1/accounts/#{@account.id}/logo", params: { file: file }, headers: api_headers(key)
    end

    def choose(choice, account: @account)
      post "/api/v1/accounts/#{account.id}/logo", params: { choice: choice }, headers: api_headers(@api_key), as: :json
    end

    def get_logo
      get "/api/v1/accounts/#{@account.id}/logo", headers: api_headers(@api_key)
    end
end
