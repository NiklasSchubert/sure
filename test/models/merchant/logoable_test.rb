require "test_helper"
require "support/logo_test_helper"

class Merchant::LogoableTest < ActiveSupport::TestCase
  include LogoTestHelper
  include ActiveJob::TestHelper

  BRANDFETCH_URL = "https://cdn.brandfetch.io/netflix.com/icon/fallback/lettermark/w/40/h/40?c=client"

  setup do
    @family = families(:dylan_family)
    Setting.stubs(:brand_fetch_client_id).returns("client")
  end

  test "shows the first logo there is, from uploaded down to Brandfetch's" do
    merchant = create_merchant(name: "Shop", website_url: "shop.example")
    merchant.logo.attach(io: file_fixture("profile_image.png").open, filename: "logo.png", content_type: "image/png")
    merchant.update_columns(logo_url: "https://bank.example/logo.png")
    stored = create_website_logo("shop.example")

    assert_match %r{\A/rails/active_storage/representations/}, merchant.display_logo_url

    merchant.logo.purge
    assert_equal "https://bank.example/logo.png", merchant.reload.display_logo_url

    merchant.update_columns(logo_url: BRANDFETCH_URL)
    assert_equal stored.url, merchant.display_logo_url

    merchant.update_columns(website_url: "netflix.com", website_domain: "netflix.com")
    assert_match %r{/brand_logos/netflix(-\h+)?\.svg\z}, merchant.reload.display_logo_url

    stored = create_website_logo("netflix.com")
    assert_equal stored.url, merchant.reload.display_logo_url

    merchant.update_columns(website_url: "other.example", website_domain: "other.example")
    assert_equal BRANDFETCH_URL, merchant.reload.display_logo_url

    merchant.update_columns(logo_url: nil)
    assert_nil merchant.display_logo_url
  end

  test "a stored logo without a picture shows nothing" do
    merchant = create_merchant(name: "Shop", website_url: "shop.example")
    merchant.update_columns(logo_url: nil)
    WebsiteLogo.create!(domain: "shop.example", checked_at: Time.current)

    assert_nil merchant.display_logo_url
  end

  test "looks for the logo of a new website once, for either type" do
    assert_enqueued_with(job: WebsiteLogoFetchJob, args: [ "shop.example" ]) do
      create_merchant(name: "Shop", website_url: "https://www.shop.example/de")
    end
    assert_enqueued_with(job: WebsiteLogoFetchJob, args: [ "synced.example" ]) do
      ProviderMerchant.create!(name: "Synced", source: "plaid", website_url: "synced.example")
    end

    create_website_logo("shop.example")
    assert_no_enqueued_jobs(only: WebsiteLogoFetchJob) do
      create_merchant(name: "Same shop", website_url: "shop.example")
      create_merchant(name: "No website")
      create_merchant(name: "At home", website_url: "nas.local")
    end
  end

  test "follows a changed and a removed website" do
    merchant = create_merchant(name: "Shop", website_url: "shop.example")

    assert_enqueued_with(job: WebsiteLogoFetchJob, args: [ "new.example" ]) { merchant.update!(website_url: "new.example") }
    assert_equal "new.example", merchant.website_domain

    merchant.update!(website_url: "")
    assert_nil merchant.website_domain
  end

  test "asks nobody while the setting is off" do
    Setting.stubs(:merchant_logo_fetch_enabled).returns(false)

    assert_no_enqueued_jobs(only: WebsiteLogoFetchJob) { create_merchant(name: "Shop", website_url: "shop.example") }
  end

  test "lists load the stored logos at once" do
    3.times do |index|
      create_merchant(name: "Shop #{index}", website_url: "shop#{index}.example")
      create_website_logo("shop#{index}.example")
    end

    merchants = @family.merchants.with_logos.to_a
    assert_no_queries { merchants.each(&:display_logo_url) }
  end

  private
    def create_merchant(**attributes) = @family.merchants.create!(attributes)
end
