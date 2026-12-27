require "test_helper"

class Merchant::SuggestionsTest < ActiveSupport::TestCase
  include EntriesTestHelper, MerchantAliasTestHelper

  setup do
    @family = families(:dylan_family)
    @admin = users(:family_admin)
    @rewe = @family.merchants.create!(name: "Rewe")
    @branch = bank_merchant("REWE Berlin Mitte")
    @transaction = import_from_bank("1", merchant: @branch)
  end

  test "asks whether a longer name is the brand it begins with" do
    suggestion = suggestions.sole

    assert_equal [ @branch, @rewe, "Rewe", 1 ],
                 [ suggestion.merchant, suggestion.target, suggestion.brand.name, suggestion.transactions_count ]
  end

  test "merging is remembered for the next transactions and not asked again" do
    suggestions.merge!(@branch, @rewe)

    assert_equal @rewe, @transaction.reload.merchant
    assert_equal @rewe, import_from_bank("2", merchant: @branch).merchant
    assert_empty suggestions.to_a
  end

  test "a declined suggestion does not come back, not even at the next sync" do
    suggestions.reject!(@branch, @rewe)
    Merchant::BrandMatcher.new(@family).apply!
    import_from_bank("2", merchant: @branch)
    import_from_bank("3", merchant: bank_merchant("REWE Berlin Mitte 0815"))

    assert_empty suggestions.select { |suggestion| suggestion.target == @rewe }
    assert_equal @branch, @transaction.reload.merchant
  end

  test "declining also counts for other merchants of the brand" do
    suggestions.reject!(@branch, @rewe)
    @rewe.update!(name: "REWE Markt")

    assert_empty suggestions.to_a
  end

  test "choosing another merchant merges into it and declines the suggested one" do
    bakery = @family.merchants.create!(name: "Bakery")
    suggestions.merge!(@branch, bakery, instead_of: @rewe)

    assert_equal bakery, @transaction.reload.merchant
    assert_empty suggestions.to_a
    assert_equal [ [ "REWE Berlin Mitte", "Rewe" ] ], @family.rejected_merchant_merges.pluck(:name, :other_name)
  end

  test "asks about merchants of the family that look alike" do
    @transaction.update!(merchant: nil)
    preferred = @family.merchants.create!(name: "Käserei Öztürk")
    other = @family.merchants.create!(name: "Kaeserei Oeztuerk GmbH")
    2.times { create_transaction(merchant: preferred) }

    suggestion = suggestions.sole
    assert_equal [ other, preferred, nil ], [ suggestion.merchant, suggestion.target, suggestion.brand ]
  end

  test "asks about short names, but about certain ones only while the automatic part is off" do
    @family.merchants.create!(name: "dm-drogerie markt")
    import_from_bank("2", merchant: bank_merchant("DM"))
    import_from_bank("3", merchant: bank_merchant("REWE SAGT DANKE"))
    assert_equal [ "DM", "REWE Berlin Mitte" ], suggestions.map { |suggestion| suggestion.merchant.name }.sort

    @family.update!(auto_merge_merchants: false)
    assert_equal [ "DM", "REWE Berlin Mitte", "REWE SAGT DANKE" ], suggestions.map { |suggestion| suggestion.merchant.name }.sort
  end

  test "does not ask about names that are certain to be different brands" do
    @transaction.update!(merchant: nil)
    [ "Shell", "Shell Energy", "Aldi Nord", "Aldi Süd", "Coles", "Coles Express", "Amazon Prime", "HUK24", "HUK-COBURG" ]
      .each { |name| @family.merchants.create!(name: name) }

    assert_empty suggestions.to_a
  end

  test "shows a user only merchants of accounts shared with them" do
    member = users(:family_member)
    hidden = import_from_bank("2", merchant: bank_merchant("REWE Hamburg"), account: accounts(:investment))

    for_member = Merchant::Suggestions.new(@family, user: member).map(&:merchant)

    assert_equal [ [ @branch ], true ], [ for_member, suggestions.map(&:merchant).include?(hidden.merchant) ]
  end

  test "a declined suggestion outlasts a change of how names are compared" do
    suggestions.reject!(@branch, @rewe)
    Merchant::NameKey.stubs(:key).with("Rewe").returns("rewe2")
    Merchant::NameKey.stubs(:key).with("REWE Berlin Mitte").returns("rewe berlin")

    assert Merchant::Roster.new(@family).rejected?(@branch, @rewe)
  end

  test "does not suggest one partial name for another" do
    @family.update!(auto_merge_merchants: false)
    [ "GOOGLE *TINDER", "GOOGLE *Roblox Corp" ].each_with_index { |name, i| import_from_bank("g#{i}", merchant: bank_merchant(name)) }
    assert_equal [ @branch ], suggestions.map(&:merchant)

    @family.merchants.create!(name: "Google")
    assert_equal [ "Google" ], suggestions.reject { |suggestion| suggestion.merchant == @branch }.map { |suggestion| suggestion.target.name }.uniq
  end

  test "names the brand only when it is certain what the target is" do
    @family.merchants.create!(name: "Penny")
    import_from_bank("2", merchant: bank_merchant("PENNY Berlin"))

    assert_equal({ "Rewe" => "Rewe", "Penny" => nil }, suggestions.to_h { |suggestion| [ suggestion.target.name, suggestion.brand&.name ] })
  end

  test "asks once about the orders of a marketplace" do
    @family.merchants.create!(name: "eBay")
    [ "EBAY O*12-34567-89012", "EBAY O*98-76543-21098" ].each { |name| import_from_bank(name, merchant: bank_merchant(name)) }

    assert_equal [ @branch ], suggestions.map(&:merchant)
  end

  test "asks about one merchant what the list asks" do
    @family.merchants.create!(name: "Käserei Öztürk")
    alike = @family.merchants.create!(name: "Kaeserei Oeztuerk GmbH")
    in_list = suggestions.to_h { |suggestion| [ suggestion.merchant, suggestion ] }

    assert_equal 2, in_list.size
    [ @branch, alike, @rewe ].each { |merchant| assert_equal in_list[merchant].to_h, suggestions.for_merchant(merchant).to_h }
  end

  test "opening one transaction does not compare all merchants with each other" do
    WeeklyCleanup::MerchantDedup.any_instance.expects(:similar_pairs).never

    assert_equal @rewe, suggestions.for_merchant(@branch).target
  end

  test "answers of another family do not count" do
    Merchant::Suggestions.new(families(:empty), user: users(:empty)).reject!(@branch, @rewe)

    assert_equal 1, suggestions.size
  end

  test "finds the question about one merchant" do
    assert_equal @rewe, suggestions.for_merchant(@branch).target
    assert_nil suggestions.for_merchant(@rewe)
    assert_nil suggestions.for_merchant(nil)
  end

  private
    def suggestions
      Merchant::Suggestions.new(@family.reload, user: @admin)
    end
end
