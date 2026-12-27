require "test_helper"

class MerchantAliasTest < ActiveSupport::TestCase
  include EntriesTestHelper, MerchantAliasTestHelper

  setup do
    @family = families(:dylan_family)
    @netflix = merchants(:netflix)
    @amazon = merchants(:amazon)
    @bank_netflix = bank_merchant("NETFLIX.COM 8812")
  end

  def names_of(merchant)
    @family.merchant_aliases.where(merchant: merchant).order(:name).pluck(:name)
  end

  test "a name is unique per family and kind, however it is written" do
    add_rule("exact", "Netflix Intl", @netflix)

    assert_predicate @family.merchant_aliases.new(match_kind: "contains", name: "netflix intl", merchant: @amazon, origin: "user"), :valid?
    same = @family.merchant_aliases.new(match_kind: "exact", name: " NETFLIX  INTL", merchant: @amazon, origin: "user")
    assert_not same.valid?
    assert same.errors.of_kind?(:name, :taken)
  end

  test "refuses unusable names, kinds and merchants of other families" do
    foreign = families(:empty).merchants.create!(name: "Foreign")
    [ { name: " " }, { name: "\u3000" }, { name: "a\0b" }, { name: "a" * 256 }, { match_kind: "regex" }, { merchant: foreign } ].each do |invalid|
      attributes = { match_kind: "exact", name: "Shop", merchant: @netflix, origin: "user" }.merge(invalid)
      assert_not @family.merchant_aliases.new(attributes).valid?, invalid.inspect
    end
  end

  test "a merge remembers the names and what already led to the sources" do
    add_rule("contains", "amzn", @amazon)
    merge_merchants(@bank_netflix, @amazon, into: @netflix)

    assert_equal [ "Amazon", "NETFLIX.COM 8812", "amzn" ], names_of(@netflix).sort
    assert_equal [ "merge", "merge", "user" ], @family.merchant_aliases.order(:origin).pluck(:origin)
  end

  test "merging back and forth leaves no name pointing at the wrong merchant" do
    other = bank_merchant("Netflix Other")
    merge_merchants(@bank_netflix, into: other, family: @family)
    merge_merchants(other, into: @bank_netflix, family: @family)

    assert_equal [ "Netflix Other" ], names_of(@bank_netflix)
    assert_empty names_of(other)
  end

  test "a merge under the same name still leads from the bank's merchant to the family's" do
    merge_merchants(bank_merchant("NETFLIX"), into: @netflix)

    assert_equal [ "NETFLIX" ], names_of(@netflix)
  end

  test "a failed merge remembers nothing" do
    Rule.stubs(:replace_merchant_references!).raises("failed")

    assert_no_difference "MerchantAlias.count" do
      assert_raises(RuntimeError) { merge_merchants(@bank_netflix, into: @netflix) }
    end
  end

  test "names follow a converted merchant and go with a deleted or unlinked one" do
    add_rule("contains", "netflix", @bank_netflix, family: @family)
    copy = @bank_netflix.convert_to_family_merchant_for(@family, name: "Netflix DE")
    assert_equal [ "netflix" ], names_of(copy)

    copy.destroy!
    assert_empty @family.merchant_aliases.reload

    add_rule("contains", "netflix", @bank_netflix, family: @family)
    theirs = add_rule("contains", "netflix", @bank_netflix, family: families(:empty))
    @bank_netflix.unlink_from_family(@family)
    assert_equal [ theirs ], MerchantAlias.all.to_a
  end

  test "a part of a name needs two characters, a whole name may be shorter" do
    { "contains" => [ "x", " x ", "店" ], "starts_with" => [ "x" ] }.each do |kind, names|
      names.each do |name|
        rule = @family.merchant_aliases.new(match_kind: kind, name: name, merchant: @netflix, origin: "user")
        assert_not rule.valid?, "#{kind} #{name}"
        assert_equal [ "Text is too short (minimum is 2 characters)" ], rule.errors.full_messages
      end
    end
    [ %w[contains hm], %w[exact x] ].each do |kind, name|
      assert_predicate @family.merchant_aliases.new(match_kind: kind, name: name, merchant: @netflix, origin: "user"), :valid?
    end
  end

  test "renaming a bank's merchant to one of the family is remembered like a merge" do
    transaction = import_from_bank("old", merchant: @bank_netflix)
    assert_equal @netflix, @bank_netflix.convert_to_family_merchant_for(@family, name: @netflix.name)
    assert_equal @netflix, transaction.reload.merchant

    assert_equal [ "NETFLIX.COM 8812" ], names_of(@netflix)
    assert_equal @netflix, import_from_bank("new", merchant: @bank_netflix).merchant
  end

  test "converting or deduplicating the matched merchant keeps the reason and the way back" do
    streaming = bank_merchant("Streaming")
    known_spelling = @family.merchant_aliases.create!(match_kind: "exact", name: @bank_netflix.name, merchant: streaming, origin: "brand")
    transaction = import_from_bank("new", merchant: @bank_netflix)

    duplicate = bank_merchant("Streaming Inc")
    duplicate.update!(website_url: "streaming.example")
    streaming.update!(website_url: "streaming.example")
    create_transaction(merchant: duplicate)
    ProviderMerchant::Enhancer.new(@family).send(:deduplicate_by_website, duplicate, "streaming.example")
    assert_equal [ duplicate, duplicate ], [ transaction.reload.merchant, known_spelling.reload.merchant ]
    assert transaction.merchant_match.current?

    copy = duplicate.convert_to_family_merchant_for(@family, name: "Streaming DE")
    assert_equal copy, transaction.reload.merchant
    assert transaction.merchant_match.current?
    assert transaction.merchant_match.undo!
    assert_equal @bank_netflix, transaction.reload.merchant
  end

  test "merged names stay known in noisy bank texts, but names of rules do not" do
    add_rule("exact", "Shop", @netflix)
    merge_merchants(@family.merchants.create!(name: "Netflix Intl"), into: @netflix)

    assert_includes @family.known_merchant_names, "Netflix Intl"
    assert_not_includes @family.known_merchant_names, "Shop"
  end

  test "users only see the known spellings of brands that they can find in a transaction" do
    own = @family.merchants.create!(name: "Lidl")
    import_from_bank("seen", merchant: bank_merchant("LIDL SAGT DANKE"))
    import_from_bank("hidden", merchant: bank_merchant("LIDL 1234"), account: accounts(:investment))
    Merchant::BrandMatcher.new(@family.reload).apply!
    add_rule("contains", "liddle", own)
    visible = ->(user) { MerchantAlias.where(merchant: own).visible_to(user).pluck(:name).sort }

    assert_equal [ "LIDL 1234", "LIDL SAGT DANKE", "liddle" ], visible.(users(:family_admin))
    assert_equal [ "LIDL SAGT DANKE", "liddle" ], visible.(users(:family_member))
  end

  test "users only see names of merchants they can see" do
    member = users(:family_member)
    hidden_account = @family.accounts.create!(name: "Hidden", balance: 0, currency: "USD", owner: users(:family_admin), accountable: Depository.new)
    create_transaction(account: hidden_account, merchant: @bank_netflix)
    hidden = add_rule("exact", "secret", @bank_netflix, family: @family)
    shown = add_rule("exact", "known", @netflix)

    assert_equal [ shown ], MerchantAlias.where(family: @family).visible_to(member).to_a
    assert_equal [ hidden, shown ].sort_by(&:id), MerchantAlias.where(family: @family).visible_to(users(:family_admin)).order(:id).to_a
  end
end
