require "test_helper"

class Merchant::BrandCatalogueTest < ActiveSupport::TestCase
  {
    "REWE SAGT DANKE 43123" => "Rewe",
    "LIDL SAGT DANKE" => "Lidl",
    "DM-DROGERIE MARKT SAGT DANKE" => "dm",
    "ALDI SUED" => "Aldi Süd",
    "Telekom Deutschland GmbH" => "Deutsche Telekom",
    "TELEFONICA GERMANY GMBH + CO. OHG" => "O2",
    "Rundfunk ARD, ZDF, DRadio" => "Rundfunkbeitrag",
    "DB Vertrieb GmbH" => "Deutsche Bahn",
    "PAYPAL *SPOTIFY" => "Spotify",
    "AMZN MKTP DE*2K45B1" => "Amazon",
    "WOOLWORTHS 1294" => "Woolworths",
    "COLES 0423" => "Coles",
    "COLES EXPRESS 1234" => "Coles Express",
    "BUNNINGS 612000" => "Bunnings",
    "7-ELEVEN 2134" => "7-Eleven",
    "MC DONALDS" => "McDonald's",
    "UBER *EATS" => "Uber Eats",
    "UBER *TRIP" => "Uber",
    "GOOGLE *YouTubePremium" => "YouTube",
    "ｾﾌﾞﾝ-ｲﾚﾌﾞﾝ" => "7-Eleven",
    "ファミリーマート" => "FamilyMart",
    "㈱ローソン" => "Lawson",
    "ﾏｸﾄﾞﾅﾙﾄﾞ" => "McDonald's",
    "ユニクロ" => "Uniqlo",
    "ドコモご利用料金" => "NTTドコモ",
    "東京ガス" => "東京ガス"
  }.each do |descriptor, brand|
    test "is sure that #{descriptor} is #{brand}" do
      identity = identify(descriptor)

      assert_equal [ brand, true ], [ identity.brand.name, identity.certain? ]
    end
  end

  {
    "REWE Berlin" => "Rewe",
    "Edeka Schmidt" => "Edeka",
    "MCDONALDS SYDNEY CBD" => "McDonald's",
    "WOOLWORTHS 1294 TOWN HALL" => "Woolworths",
    "ファミリーマート 新宿店" => "FamilyMart",
    "セブンイレブン 渋谷2丁目店" => "7-Eleven",
    "Shell Energy Retail" => "Shell Energy",
    "dm" => "dm",
    "KFC" => "KFC",
    "Müller" => "Müller",
    "LINE" => "LINE",
    "Guardian" => "Amcal",
    "Netto" => "Netto",
    "Degussa" => "Oldenburgische Landesbank",
    "Priceline" => "Priceline Pharmacy",
    "Otto" => "OTTO",
    "Peter Hahn" => "Peter Hahn",
    "IKEA Restaurant" => "IKEA",
    "Costco Gasoline" => "Costco",
    "Office" => "Office",
    "Birthday" => "バースデイ",
    "Adler" => "Adler",
    "Columbia" => "Columbia",
    "Picnic" => "Picnic",
    "Wako" => "和幸",
    "Paprika" => "Paprika",
    "Cockpit" => "Cockpit",
    "Tear" => "ティア",
    "Loft" => "ロフト",
    "Workman" => "ワークマン",
    "Reno" => "Reno",
    "Edition" => "Edition",
    "Weekday" => "Weekday",
    "Plush" => "Plush"
  }.each do |descriptor, brand|
    test "only suspects that #{descriptor} is #{brand}" do
      identity = identify(descriptor)

      assert_equal [ brand, false ], [ identity.brand.name, identity.certain? ]
    end
  end

  {
    "Shell Energy" => "Shell",
    "Coles Express" => "Coles",
    "Woolworth" => "Woolworths",
    "Aldi Nord" => "Aldi Süd",
    "ALDI TALK" => "Aldi",
    "Applebees" => "Apple",
    "Uber Eats" => "Uber",
    "Amazon Prime Video" => "Amazon",
    "Netto Marken-Discount" => "Netto",
    "HUK24" => "HUK-COBURG",
    "NTT東日本" => "NTTドコモ",
    "JR西日本" => "JR東日本",
    "ローソン銀行" => "Lawson",
    "dカード" => "NTTドコモ",
    "au PAY" => "au",
    "auかんたん決済" => "au",
    "モバイルSuica" => "JR東日本"
  }.each do |descriptor, other_brand|
    test "keeps #{descriptor} apart from #{other_brand}" do
      brands = identify(descriptor).brands.map(&:name)

      assert_not_includes brands, other_brand
      assert_equal other_brand, identify(other_brand).brand.name
    end
  end

  [ "Max Müller", "Star Alliance", "Family Dental", "Post", "Targetti", "Linear GmbH", "Paulaner am Dom", "Ladenbäckerei", "山田商店", "###", "" ].each do |name|
    test "knows nothing about #{name.inspect}" do
      assert_nil identify(name)
    end
  end

  test "is not sure of a name that several brands have" do
    identity = identify("Total")

    assert_operator identity.brands.size, :>, 1
    assert_not identity.certain?
  end

  test "Aldi stands for both of its companies" do
    aldi, south, north, shell = [ "Aldi", "Aldi Süd", "Aldi Nord", "Shell" ].map { |name| identify(name).brand }

    assert aldi.related_to?(south)
    assert south.related_to?(aldi)
    assert_not south.related_to?(north)
    assert_not aldi.related_to?(shell)
  end

  {
    "マツモトキヨシ" => "matsukiyo.co.jp", "ドン・キホーテ" => "donki.com", "Kaufland" => "kaufland.de", "H&M" => "hm.com",
    "XXXLutz" => "xxxlutz.de", "Reece" => "reece.com.au", "Muji" => "muji.com", "Saizeriya" => "saizeriya.co.jp",
    "Samsonite" => "samsonite.com", "Lululemon" => "lululemon.com", "ジョーシン" => "joshin.co.jp", "Exxon" => "exxon.com",
    "Sky" => nil, "バイク王" => nil, "Christ" => nil
  }.each do |name, website|
    test "leads to #{website || "no website"} for #{name}" do
      brand = identify(name).brand

      assert_equal [ name, website ], [ brand.name, brand.website ]
    end
  end

  test "a website of nothing but a country's ending names nobody" do
    assert_nil identify("co.jp")
  end

  test "no website is a shop system, a branch finder or a holding" do
    allowed = %w[
      aws.amazon.com music.apple.com tv.apple.com one.google.com play.google.com cloud.google.com workspace.google.com
      ads.google.com music.youtube.com azure.microsoft.com plus.rtl.de sport.optus.com.au network.mobile.rakuten.co.jp
      shopping.yahoo.co.jp travel.rakuten.co.jp post.japanpost.jp pay.line.me go.goinc.jp service.nsw.gov.au ptv.vic.gov.au
      waterworks.metro.tokyo.lg.jp kotsu.metro.tokyo.jp gls-group.com transperth.wa.gov.au insurance.woolworths.com.au
    ]
    websites = catalogue["brands"].filter_map { |brand| brand["website"] }
    odd = websites.select { |website| website.match?(/\A[^.]+\.[^.]+\.(?!(?:au|jp|uk)\z)|\A[^.]+\.[^.]+\.[^.]+\.|(?:-|\b)(?:group|corporate|holding|global)\.|-(?:tw|usa|uk)\./) }

    assert_empty odd - allowed
  end

  test "knows the websites of everyday merchants" do
    names = [ "Woolworths", "Coles", "7-Eleven", "FamilyMart", "Lawson", "Amazon" ]

    assert_equal %w[woolworths.com.au coles.com.au 7-eleven.com family.co.jp lawson.co.jp amazon.com],
                 names.map { |name| identify(name).brand.website }
  end

  # They were written by Merchant::NameKey, so changing it takes a new build
  test "the shipped spellings are what names are reduced to today" do
    unknown = catalogue["brands"].map { |brand| brand["name"] }.reject { |name| catalogue["spellings"].key?(Merchant::NameKey.key(name)) }

    assert_empty unknown, "Run script/merchant_brands/build.rb"
  end

  private
    def catalogue
      @catalogue ||= JSON.parse(Merchant::BrandCatalogue::PATH.read)
    end

    def identify(name)
      Merchant::BrandCatalogue.identify(name)
    end
end
