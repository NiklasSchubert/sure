require "test_helper"
require "support/logo_test_helper"

class WebsiteLogosControllerTest < ActionDispatch::IntegrationTest
  include LogoTestHelper
  include EntriesTestHelper

  test "serves the picture to keep, to signed-in users only" do
    logo = create_website_logo("shop.example")

    get logo.url
    assert_redirected_to new_session_url

    sign_in users(:family_member)
    get logo.url
    assert_response :success
    assert_equal [ "webp", "image/webp" ], [ response.body, response.media_type ]
    assert_includes response.headers["Cache-Control"], "immutable"
    assert_includes response.headers["Cache-Control"], "private"
  end

  test "answers 404 without a picture" do
    sign_in users(:family_admin)

    get website_logo_url(WebsiteLogo.create!(domain: "shop.example"))
    assert_response :not_found
    get website_logo_url(SecureRandom.uuid)
    assert_response :not_found
  end

  test "the lists show the stored logo" do
    sign_in users(:family_admin)
    merchants(:netflix).update!(website_url: "shop.example")
    logo = create_website_logo("shop.example")

    get family_merchants_url

    assert_select "img[src='#{logo.url}']"
  end

  test "no page asks for the stored logo of each merchant" do
    user = users(:family_admin)
    sign_in user
    user.update!(preferences: user.preferences.to_h.merge("show_split_grouped" => true))
    merchants = 5.times.map do |index|
      create_website_logo("shop#{index}.example")
      user.family.merchants.create!(name: "Shop #{index}", website_url: "shop#{index}.example")
    end
    parents = merchants.drop(1).map do |merchant|
      create_transaction(merchant:).tap do |entry|
        entry.split!([ { name: "Part", amount: 40, merchant_id: merchants.first.id }, { name: "Rest", amount: 60, merchant_id: merchant.id } ])
      end
    end
    mixed = create_transaction(merchant: merchants.first)
    mixed.split!(merchants.map { |merchant| { name: merchant.name, amount: 20, merchant_id: merchant.id } })
    user.api_keys.active.destroy_all
    api_key = ApiKey.create!(user:, name: "Logos", key: ApiKey.generate_secure_key, scopes: [ "read_write" ], source: "web")

    # A page may load the logos of a few lists, but not of each merchant in one
    {
      entry_path(create_transaction(merchant: merchants.first)) => 2,
      new_transaction_path => 2,
      new_transaction_split_path(create_transaction) => 1,
      transactions_path => 2,
      merchant_path(merchants.first) => 3,
      account_path(parents.first.account, tab: "activity") => 2,
      family_merchants_path => 1,
      transactions_merchant_filter_path => 1,
      api_v1_merchants_path => 1,
      api_v1_transactions_path => 1,
      api_v1_transaction_split_path(mixed.entryable) => 1
    }.each do |path, limit|
      # Would answer from the page before
      ActiveRecord::Base.connection.clear_query_cache
      queries = capture_sql_queries { get path, headers: { "X-Api-Key" => api_key.plain_key } }

      assert_response :success, path
      loads = queries.grep(/FROM "website_logos"/)
      assert_includes 1..limit, loads.size, "#{path}\n#{loads.join("\n")}"
    end
  end
end
