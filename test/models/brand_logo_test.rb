require "test_helper"

class BrandLogoTest < ActiveSupport::TestCase
  test "finds a brand by the website, including its subdomains" do
    assert_equal "netflix", slug(website_url: "https://www.netflix.com/de/")
    assert_equal "ebay", slug(website_url: "kundenservice.ebay.de")
    assert_equal "applemusic", slug(website_url: "music.apple.com")
    assert_equal "apple", slug(website_url: "support.apple.com")
    assert_nil slug(website_url: "notnetflix.com")
    assert_nil slug(website_url: "netflix.com.shop.example")
  end

  test "finds a brand by its exact name in any spelling" do
    {
      "NETFLIX.COM" => "netflix", " netflix " => "netflix", "ＮＥＴＦＬＩＸ" => "netflix", "ﾈｯﾄﾌﾘｯｸｽ" => "netflix",
      "McDonald's" => "mcdonalds", "マクドナルド" => "mcdonalds", "ﾏｸﾄﾞﾅﾙﾄﾞ" => "mcdonalds", "H & M" => "handm",
      "1&1" => "1and1", "ALDI SÜD" => "aldisud", "Aldi Su\u0308d" => "aldisud", "dm-drogerie markt" => "dm"
    }.each { |name, expected| assert_equal expected, slug(name:), name }

    [ "Netflix Party", "Otto Müller", "11", "", nil ].each { |name| assert_nil slug(name:), name.inspect }
  end

  test "a website outranks the name" do
    assert_nil slug(name: "Target", website_url: "target.com.au")
    assert_equal "netflix", slug(name: "Target", website_url: "netflix.com")
  end

  test "the website filled in for a recognized brand keeps the logo of its name" do
    brands = JSON.parse(Merchant::BrandCatalogue::PATH.read).fetch("brands")
    recognized = brands.select { |brand| brand["website"] && Merchant::BrandCatalogue.identify(brand["name"]).certain? }
    logos_by_name = recognized.to_h { |brand| [ brand, slug(name: brand["name"]) ] }.compact

    assert_operator logos_by_name.size, :>, 100
    logos_by_name.each { |brand, expected| assert_equal expected, slug(name: brand["name"], website_url: brand["website"]), brand["name"] }
  end

  test "every brand has its picture" do
    slugs = (BrandLogo::INDEX["domains"].values + BrandLogo::INDEX["names"].values).uniq
    pictures = Dir[Rails.root.join("app/assets/images/brand_logos/*.svg")].map { |path| File.basename(path, ".svg") }

    assert_equal pictures.sort, slugs.sort
  end

  test "the app ships the same brands" do
    app_pack = JSON.parse(Rails.root.join("mobile/assets/brand_logos.json").read)

    assert_equal BrandLogo::INDEX, app_pack.except("logos")
  end

  private
    def slug(name: "Some shop", website_url: nil)
      BrandLogo.slug_for(FamilyMerchant.new(name:, website_url:))
    end
end
