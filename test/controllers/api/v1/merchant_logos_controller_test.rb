# frozen_string_literal: true

require "test_helper"
require "support/logo_test_helper"

class Api::V1::MerchantLogosControllerTest < ActionDispatch::IntegrationTest
  include LogoTestHelper

  setup do
    @user = users(:family_admin)
    @merchant = @user.family.merchants.create!(name: "Invented Shop", website_url: "shop.example")
    @headers = headers_for(@user)
  end

  test "upload replaces the logo and answers with its new address" do
    upload
    assert_response :success
    first_url = response.parsed_body["logo_url"]
    assert_equal logo_api_v1_merchant_url(@merchant, v: @merchant.reload.logo.blob.checksum), first_url
    assert response.parsed_body["has_uploaded_logo"]

    upload file: fixture_file_upload("square-placeholder.png", "image/png")
    assert_response :success
    assert_not_equal first_url, response.parsed_body["logo_url"]

    get response.parsed_body["logo_url"], headers: @headers
    assert_equal "WEBP", response.body.byteslice(8, 4)
  end

  test "removing the logo brings back the stored one of the website" do
    upload
    stored = create_website_logo("shop.example")

    delete logo_api_v1_merchant_url(@merchant), headers: @headers

    assert_response :success
    assert_equal logo_api_v1_merchant_url(@merchant, v: stored.version), response.parsed_body["logo_url"]
    assert_not response.parsed_body["has_uploaded_logo"]
    assert_not @merchant.reload.logo.attached?

    delete logo_api_v1_merchant_url(@merchant), headers: @headers
    assert_response :success
  end

  test "refuses what the web form refuses" do
    text = Rack::Test::UploadedFile.new(StringIO.new("not a picture"), "text/plain", true, original_filename: "logo.txt")
    too_large = file_fixture("profile_image.png").binread + "\x00" * FamilyMerchant::LOGO_MAX_SIZE
    too_large = Rack::Test::UploadedFile.new(StringIO.new(too_large), "image/png", true, original_filename: "logo.png")

    { nil => "missing_file", "text" => "missing_file", text => "unprocessable_entity", too_large => "unprocessable_entity" }.each do |file, code|
      upload(file:)

      assert_response :unprocessable_entity
      assert_equal code, response.parsed_body["error"]
      assert_predicate response.parsed_body["message"], :present?
    end
    assert_not @merchant.reload.logo.attached?
  end

  test "members may, guests may not, as on the web" do
    @user.family.users.where.not(id: @user.id).destroy_all
    %w[member guest].each do |role|
      user = @user.family.users.create!(email: "#{role}@logo.example", password: "Password1!", role:)
      headers = headers_for(user)
      expected = role == "guest" ? :forbidden : :success

      upload(headers:)
      assert_response expected
      delete logo_api_v1_merchant_url(@merchant), headers: headers
      assert_response expected
    end
  end

  test "needs a sign-in and the write scope" do
    upload headers: {}
    assert_response :unauthorized
    delete logo_api_v1_merchant_url(@merchant)
    assert_response :unauthorized

    read_only = headers_for(@user, scopes: [ "read" ], source: "mobile")
    upload headers: read_only
    assert_response :forbidden
    delete logo_api_v1_merchant_url(@merchant), headers: read_only
    assert_response :forbidden
  end

  test "changes neither foreign nor shared merchants" do
    foreign = families(:empty).merchants.create!(name: "Foreign")
    upload merchant: foreign
    assert_response :not_found
    assert_equal "not_found", response.parsed_body["error"]

    shared = ProviderMerchant.create!(name: "Shared", source: "plaid")
    transactions(:one).update!(merchant: shared)
    upload merchant: shared
    assert_response :unprocessable_entity
    assert_equal "not_own_merchant", response.parsed_body["error"]
    assert_not shared.reload.logo.attached?
  end

  test "serves the stored logo of the website by the merchant's own rules" do
    stored = create_website_logo("shop.example", body: "stored")
    get api_v1_merchant_url(@merchant), headers: @headers
    url = response.parsed_body["logo_url"]
    assert_equal logo_api_v1_merchant_url(@merchant, v: stored.version), url

    get url, headers: @headers
    assert_equal [ "stored", "image/webp" ], [ response.body, response.media_type ]

    get url
    assert_response :unauthorized
    get url, headers: headers_for(users(:empty))
    assert_response :not_found
  end

  test "a logo from the bank connection outranks the stored one, Brandfetch's does not" do
    stored = create_website_logo("shop.example")
    { "https://bank.example/logo.png" => "https://bank.example/logo.png",
      "https://cdn.brandfetch.io/shop.example/icon/fallback/lettermark/w/40/h/40?c=x" => logo_api_v1_merchant_url(@merchant, v: stored.version)
    }.each do |delivered, expected|
      @merchant.update_columns(logo_url: delivered)
      get api_v1_merchant_url(@merchant), headers: @headers
      assert_equal expected, response.parsed_body["logo_url"]
    end
  end

  private
    def upload(merchant: @merchant, file: fixture_file_upload("profile_image.png", "image/png"), headers: @headers)
      post logo_api_v1_merchant_url(merchant), params: { file: }.compact, headers: headers
    end

    def headers_for(user, **options)
      user.api_keys.active.where(source: options.fetch(:source, "web")).destroy_all
      key = ApiKey.create!(user:, name: "Logos #{options[:source]}", key: ApiKey.generate_secure_key, scopes: [ "read_write" ], source: "web", **options)
      { "X-Api-Key" => key.plain_key }
    end
end
