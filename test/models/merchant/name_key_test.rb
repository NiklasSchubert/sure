require "test_helper"

class Merchant::NameKeyTest < ActiveSupport::TestCase
  {
    "Whole Foods, Inc." => "whole foods",
    "TARGET #1234" => "target",
    "WOOLWORTHS 1294" => "woolworths",
    "REWE SAGT DANKE 43123" => "rewe",
    "ROSSMANN//BERLIN/DE" => "rossmann",
    "Telekom Deutschland GmbH" => "telekom deutschland",
    "TELEFONICA GERMANY GMBH + CO. OHG" => "telefonica germany",
    "Müller" => "mueller",
    "MUELLER" => "mueller",
    "Café Zürich" => "cafe zuerich",
    "PAYPAL *SPOTIFY" => "spotify",
    "SumUp *Kaffee Haus" => "kaffee haus",
    "SPOTIFY P1A2B3C4D5" => "spotify",
    "AMZN MKTP DE*2K45B1" => "amzn mktp de",
    "EBAY O*12-34567-89012" => "ebay",
    "㈱ローソン" => "ロソン",
    "株式会社ローソン" => "ロソン",
    "ﾛｰｿﾝ" => "ロソン",
    "ﾌｧﾐﾘ-ﾏ-ﾄ" => "フアミリマト",
    "ﾌｱﾐﾘｰﾏｰﾄ" => "フアミリマト",
    "全日空" => "全日空"
  }.each do |name, expected|
    test "reads #{name} as #{expected}" do
      assert_equal expected, Merchant::NameKey.words(name)
    end
  end

  test "names that differ only in spaces and apostrophes have one key" do
    keys = [ "Mc Donalds", "McDonald's", "MCDONALD’S", "Mcdonalds 0123" ].map { |name| Merchant::NameKey.key(name) }

    assert_equal [ "mcdonalds" ], keys.uniq
  end

  test "keeps names whose numbers or legal forms are all there is" do
    assert_equal "7 eleven", Merchant::NameKey.words("7-Eleven")
    assert_equal "1 and 1", Merchant::NameKey.words("1&1")
    assert_equal "company", Merchant::NameKey.words("Company")
  end

  test "has nothing left of names without letters or digits" do
    assert_equal "", Merchant::NameKey.words("###")
    assert_equal "", Merchant::NameKey.words(nil)
  end
end
