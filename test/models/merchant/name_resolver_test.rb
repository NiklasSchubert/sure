require "test_helper"

class Merchant::NameResolverTest < ActiveSupport::TestCase
  include MerchantAliasTestHelper

  setup do
    @family = families(:dylan_family)
    @netflix = merchants(:netflix)
    @amazon = merchants(:amazon)
  end

  def resolve(name = nil, transaction_name: nil)
    Merchant::NameResolver.new(@family).resolve(merchant_name: name, transaction_name: transaction_name)
  end

  test "each kind matches its part of the name" do
    {
      "exact" => [ "NETFLIX INTL", [ "Netflix Intl Berlin", "My Netflix Intl" ] ],
      "starts_with" => [ "Netflix Intl Berlin", [ "My Netflix Intl" ] ],
      "contains" => [ "My Netflix Intl", [ "Netflix" ] ]
    }.each do |kind, (hit, misses)|
      rule = add_rule(kind, "netflix intl", @netflix)

      assert_equal @netflix.id, resolve(hit).merchant_id, kind
      misses.each { |miss| assert_nil resolve(miss), "#{kind} #{miss}" }
      rule.destroy!
    end
  end

  test "compares case, width and spaces evenly but keeps umlauts and Japanese apart" do
    add_rule("exact", "Müller  Straße", @netflix)
    add_rule("exact", "ローソン", @amazon)

    assert_equal @netflix.id, resolve("MÜLLER STRASSE").merchant_id
    assert_equal @netflix.id, resolve("Mu\u0308ller Straße").merchant_id
    assert_equal @amazon.id, resolve("\uFF9B\uFF70\uFF7F\uFF9D").merchant_id
    assert_nil resolve("Muller Strasse")
    assert_nil resolve("ロ一ソン")
  end

  test "the most specific name decides" do
    add_rule("contains", "amazon prime video", @netflix)
    add_rule("starts_with", "amazon", @amazon)
    assert_equal @amazon.id, resolve("Amazon Prime Video DE").merchant_id

    add_rule("starts_with", "amazon prime", @netflix)
    assert_equal @netflix.id, resolve("Amazon Prime Video DE").merchant_id

    add_rule("exact", "amazon prime video de", @amazon)
    assert_equal @amazon.id, resolve("Amazon Prime Video DE").merchant_id
  end

  test "the longer of two contained names decides, and two as long only when they agree" do
    add_rule("contains", "shop", @amazon)
    longer = add_rule("contains", "video", @netflix)
    assert_equal longer.id, resolve("Video Shop").alias_id

    tie = add_rule("contains", "store", @amazon)
    assert_nil resolve("Video Store Shop")

    tie.update!(merchant: @netflix)
    assert_equal @netflix.id, resolve("Video Store Shop").merchant_id
  end

  test "the name of the transaction only counts without a merchant and for the user's rules" do
    add_rule("contains", "netflix", @netflix)
    MerchantAlias.remember_merge!(@family, sources: [ bank_merchant("Amzn Mktp") ], target: @amazon)

    assert_equal "transaction_name", resolve(transaction_name: "PAYPAL NETFLIX").reason["matched_on"]
    assert_equal "merchant_name", resolve("Netflix Inc").reason["matched_on"]
    assert_nil resolve("PayPal", transaction_name: "PAYPAL NETFLIX")
    assert_nil resolve(transaction_name: "AMZN MKTP")
    assert_equal @amazon.id, resolve("AMZN MKTP").merchant_id
  end

  test "rules also apply to the merchant a merge leads to, but never go in circles" do
    merged = bank_merchant("Nflx Berlin")
    MerchantAlias.remember_merge!(@family, sources: [ merged ], target: @netflix)
    rule = add_rule("exact", @netflix.name, @amazon)

    decision = resolve("NFLX BERLIN")
    assert_equal [ @amazon.id, rule.id, @netflix.id, @netflix.name ],
                 [ decision.merchant_id, decision.alias_id, *decision.reason.values_at("via_merchant_id", "via_merchant_name") ]
    assert_nil resolve(@netflix.name).reason["via_merchant_id"]

    back = add_rule("exact", @amazon.name, @netflix)
    assert_equal @amazon.id, resolve("Nflx Berlin").merchant_id

    back.destroy!
    rule.update!(merchant: merged)
    assert_equal merged.id, resolve("Nflx Berlin").merchant_id
  end

  test "names of other families do not count" do
    other_family = families(:empty)
    add_rule("exact", "Netflix Intl", other_family.merchants.create!(name: "Theirs"))

    assert_nil resolve("Netflix Intl")
  end
  # What is stored is compared as it is, so a change of MerchantAlias.normalize
  # has to recompute normalized_name
  test "names stored before still match" do
    family = families(:dylan_family)
    { "Müller Straße" => "müller strasse", "ﾛｰｿﾝ  新宿" => "ローソン 新宿", "REWE SAGT DANKE 43123" => "rewe sagt danke 43123",
      "PAYPAL *SPOTIFY" => "paypal *spotify" }.each do |name, stored|
      MerchantAlias.insert!({ family_id: family.id, merchant_id: merchants(:netflix).id, name: name, normalized_name: stored, match_kind: "exact", origin: "merge" })

      assert_equal merchants(:netflix).id, Merchant::NameResolver.new(family).resolve(merchant_name: name)&.merchant_id, name
    end
  end
end
