require "test_helper"
require "support/logo_test_helper"

class WebsiteLogoTest < ActiveSupport::TestCase
  include LogoTestHelper

  test "takes the domain from what people enter as a website" do
    {
      "https://www.Shop.example/path?q=1#top" => "shop.example",
      "shop.example." => "shop.example",
      "http://shop.example:8080" => "shop.example",
      " www.shop.co.jp " => "shop.co.jp"
    }.each { |website, domain| assert_equal domain, WebsiteLogo.domain_from(website), website }
  end

  test "has no domain for what is not on the public internet" do
    [ nil, "", "shop", "localhost", "192.168.1.1", "http://10.0.0.1/", "http://[::1]/", "nas.local", "wiki.corp",
      "router.home.arpa", "https://user@shop.example", "my shop.example" ].each do |website|
      assert_nil WebsiteLogo.domain_from(website), website.inspect
    end
  end

  test "is due when never checked, a month after a find and three days after a miss" do
    never = WebsiteLogo.create!(domain: "never.example")
    found_lately = WebsiteLogo.create!(domain: "a.example", version: "v", checked_at: 29.days.ago)
    found_long_ago = WebsiteLogo.create!(domain: "b.example", version: "v", checked_at: 31.days.ago)
    missed_lately = WebsiteLogo.create!(domain: "c.example", checked_at: 2.days.ago)
    missed_long_ago = WebsiteLogo.create!(domain: "d.example", checked_at: 4.days.ago)

    due = [ never, found_long_ago, missed_long_ago ]
    assert_equal due.map(&:domain).sort, WebsiteLogo.due.pluck(:domain).sort
    assert_equal due, [ never, found_lately, found_long_ago, missed_lately, missed_long_ago ].select(&:due?)
  end

  test "refresh stores the picture and has the cached lists drawn again" do
    merchant = families(:dylan_family).merchants.create!(name: "Shop", website_url: "shop.example")
    merchant.update_columns(updated_at: 1.day.ago)
    logo = WebsiteLogo.create!(domain: "shop.example")
    finds "one"

    logo.refresh

    assert_equal "one", logo.data
    assert_not logo.due?
    assert_equal "/website_logos/#{logo.id}?v=#{logo.version}", merchant.reload.display_logo_url
    assert_operator merchant.updated_at, :>, 1.hour.ago
  end

  test "the address changes with the picture only" do
    logo = WebsiteLogo.create!(domain: "shop.example")
    finds "one"
    logo.refresh
    first_url = logo.url
    logo.refresh
    assert_equal first_url, logo.url

    finds "two"
    logo.refresh
    assert_not_equal first_url, logo.url
    assert_equal "two", logo.reload.data
  end

  test "keeps the stored picture when the site has none anymore" do
    logo = create_website_logo("shop.example", body: "one")
    logo.update!(checked_at: 40.days.ago)
    finds nil

    logo.refresh

    assert_equal "one", logo.reload.data
    assert_not logo.due?
  end

  test "reports a miss once, without naming a family" do
    logo = WebsiteLogo.create!(domain: "shop.example")
    finds nil

    assert_difference -> { DebugLogEntry.where(category: "merchant_logo").count }, 1 do
      2.times { logo.refresh }
    end
    entry = DebugLogEntry.where(category: "merchant_logo").last
    assert_equal({ "domain" => "shop.example" }, entry.metadata)
    assert_nil entry.family_id
    assert_nil logo.url
    assert_nil logo.data
  end

  private
    def finds(webp)
      WebsiteLogo::Fetcher.any_instance.stubs(:webp).returns(webp)
    end
end
