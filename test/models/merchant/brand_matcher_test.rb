require "test_helper"

class Merchant::BrandMatcherTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, EntriesTestHelper, MerchantAliasTestHelper

  setup do
    @family = families(:dylan_family)
    @own = @family.merchants.create!(name: "Mcdonalds")
  end

  test "the family's own merchant takes over the bank's spellings, marked and with a way back" do
    from_bank = bank_merchant("MCDONALDS 0423")
    transaction = import_from_bank("1", merchant: from_bank)

    assert_equal 1, apply!

    match = transaction.reload.merchant_match
    assert_equal @own, transaction.merchant
    assert_equal [ true, "brand", "certain", "MCDONALDS 0423" ], [ match.current?, match.origin, match.confidence, match.original_merchant_name ]
    assert_equal "brand", @family.merchant_aliases.sole.origin

    assert match.undo!
    assert_equal from_bank, transaction.reload.merchant
  end

  test "later transactions follow without another run" do
    from_bank = bank_merchant("マクドナルド")
    import_from_bank("1", merchant: from_bank)
    apply!

    assert_equal @own, import_from_bank("2", merchant: from_bank).merchant
  end

  test "running again changes nothing" do
    transaction = import_from_bank("1", merchant: bank_merchant("MC DONALDS"))
    apply!

    assert_no_changes -> { [ transaction.reload.updated_at, @family.merchant_aliases.pluck(:id, :updated_at) ] } do
      assert_equal 0, apply!
    end
  end

  test "undone matches do not come back" do
    from_bank = bank_merchant("MC DONALDS")
    one, other = %w[1 2].map { |id| import_from_bank(id, merchant: from_bank) }
    apply!
    one.reload.merchant_match.undo!
    @family.merchant_aliases.sole.existing_transactions(users(:family_admin)).undo!
    assert_equal from_bank, other.reload.merchant

    assert_equal 0, apply!
    %w[1 2].each { |id| assert_equal from_bank, import_from_bank(id, merchant: from_bank).merchant }
  end

  test "a deleted match is not found again, others of the brand still are" do
    from_bank = bank_merchant("MC DONALDS")
    transaction = import_from_bank("1", merchant: from_bank)
    apply!
    @family.merchant_aliases.sole.undo_and_destroy!(users(:family_admin))
    second = import_from_bank("2", merchant: bank_merchant("MCDONALDS 0077"))

    assert_equal 1, apply!
    assert_equal from_bank, transaction.reload.merchant
    assert_equal from_bank, import_from_bank("3", merchant: from_bank).merchant
    assert_equal @own, second.reload.merchant
  end

  test "what the user or a rule decided stays" do
    from_bank = bank_merchant("MC DONALDS")
    chosen = import_from_bank("1", merchant: from_bank)
    chosen.lock_attr!(:merchant_id)
    by_rule = import_from_bank("2")
    by_rule.enrich_attribute(:merchant_id, from_bank.id, source: "rule")

    assert_equal 0, apply!
    assert_equal [ from_bank, from_bank ], [ chosen, by_rule ].map { |transaction| transaction.reload.merchant }
  end

  test "names the user decided about lead where the user said" do
    other = @family.merchants.create!(name: "Snacks")
    from_bank = bank_merchant("MC DONALDS")
    add_rule("starts_with", "mc don", other)
    transaction = import_from_bank("1", merchant: from_bank)

    assert_equal 0, apply!
    assert_equal other, transaction.reload.merchant
    assert_equal [ "user" ], @family.merchant_aliases.pluck(:origin)
  end

  test "a merge by hand decides where other spellings go" do
    @own.destroy!
    maccas = @family.merchants.create!(name: "Maccas run")
    merge_merchants(bank_merchant("McDonald's"), into: maccas)
    transaction = import_from_bank("1", merchant: bank_merchant("MCDONALDS 0423"))

    assert_equal 1, apply!
    assert_equal maccas, transaction.reload.merchant
  end

  test "two of the bank's merchants become the one named like the brand" do
    @own.destroy!
    spelled_out = bank_merchant("McDonald's")
    import_from_bank("1", merchant: spelled_out)
    other = import_from_bank("2", merchant: bank_merchant("MCDONALDS 0423"))
    another = import_from_bank("3", merchant: bank_merchant("MCDONALDS 0424"))

    assert_equal 2, apply!
    assert_equal [ spelled_out, spelled_out ], [ other, another ].map { |transaction| transaction.reload.merchant }
  end

  test "a merchant made later takes over what was already matched" do
    @own.destroy!
    import_from_bank("1", merchant: bank_merchant("McDonald's"))
    other = import_from_bank("2", merchant: bank_merchant("MCDONALDS 0423"))
    apply!
    own = @family.merchants.create!(name: "Mcdonalds")

    assert_equal 2, apply!
    assert_equal own, other.reload.merchant
    assert_equal "MCDONALDS 0423", other.merchant_match.original_merchant_name
  end

  test "a bank merchant that is alone stays, and nothing gets created" do
    transaction = import_from_bank("1", merchant: bank_merchant("REWE SAGT DANKE"))

    assert_no_difference [ "Merchant.count", "MerchantAlias.count" ] do
      assert_equal 0, apply!
    end
    assert_equal "REWE SAGT DANKE", transaction.reload.merchant.name
  end

  test "names that only resemble a brand stay" do
    [ "Shell", "Dm", "Woolworths" ].each { |name| @family.merchants.create!(name: name) }
    names = [ "Shell Energy", "dm", "Amazon Prime Video", "Woolworth", "MCDONALDS SYDNEY CBD", "Shellys Cafe" ]
    names.each { |name| import_from_bank(name, merchant: bank_merchant(name)) }

    assert_equal 0, apply!
  end

  test "both Aldi companies follow the one merchant the family has" do
    aldi = @family.merchants.create!(name: "Aldi")
    transactions = [ "ALDI SUED", "ALDI NORD" ].map { |name| import_from_bank(name, merchant: bank_merchant(name)) }

    assert_equal 2, apply!
    assert_equal [ aldi, aldi ], transactions.map { |transaction| transaction.reload.merchant }
  end

  test "without a merchant of the family both Aldi companies stay apart" do
    [ "ALDI SUED", "ALDI NORD" ].each { |name| import_from_bank(name, merchant: bank_merchant(name)) }

    assert_equal 0, apply!
  end

  test "two merchants the family made for one brand are both kept" do
    @family.merchants.create!(name: "McDonald's")
    import_from_bank("1", merchant: bank_merchant("MCDONALDS 0423"))

    assert_equal 0, apply!
  end

  test "does nothing when the family turned it off, for new transactions as well" do
    from_bank = bank_merchant("MC DONALDS")
    matched = import_from_bank("1", merchant: from_bank)
    apply!
    @family.update!(auto_merge_merchants: false)
    import_from_bank("2", merchant: bank_merchant("MCDONALDS 0423"))

    assert_equal 0, apply!
    assert_equal from_bank, import_from_bank("3", merchant: from_bank, account: Account.find(accounts(:depository).id)).merchant
    assert_equal @own, matched.reload.merchant
  end

  test "fills in a missing website once and never replaces one" do
    lidl = @family.merchants.create!(name: "Lidl", website_url: "example.com")
    apply!
    assert_equal [ "mcdonalds.com", "example.com" ], [ @own, lidl ].map { |merchant| merchant.reload.website_url }

    @own.update!(website_url: nil)
    apply!
    assert_nil @own.reload.website_url
  end

  test "leaves merchants alone that have a logo or are only named by a word" do
    with_logo = @family.merchants.create!(name: "Lidl", logo_url: "https://example.com/logo.png")
    words = [ "Office", "Birthday", "Adler", "Columbia", "Picnic", "Loft", "Edition" ].map { |name| @family.merchants.create!(name: name) }
    apply!

    assert_empty [ with_logo, *words ].filter_map { |merchant| merchant.reload.website_url }
    assert_equal "https://example.com/logo.png", with_logo.logo_url
  end

  {
    "a rule for the name" => -> { add_rule("exact", "mc donalds", @family.merchants.create!(name: "Snacks")) },
    "a rule for the beginning of the name" => -> { add_rule("starts_with", "mc don", @family.merchants.create!(name: "Snacks")) },
    "the answer that they differ" => -> { RejectedMerchantMerge.remember!(@family, "MC DONALDS", "Mcdonalds") },
    "turning it off" => -> { Family.find(@family.id).update!(auto_merge_merchants: false) }
  }.each do |decision, decide|
    test "#{decision} counts while brands are being matched" do
      transaction = import_from_bank("1", merchant: from_bank = bank_merchant("MC DONALDS"))
      matcher = Merchant::BrandMatcher.new(@family.reload)
      assert_equal 1, matcher.matches.size
      instance_exec(&decide)

      assert_no_changes -> { MerchantAlias.pluck(:merchant_id, :origin) } do
        assert_equal 0, matcher.apply!
      end
      assert_equal from_bank, transaction.reload.merchant
    end
  end

  test "leaves shared merchants and other families alone" do
    from_bank = bank_merchant("MC DONALDS")
    import_from_bank("1", merchant: from_bank)
    theirs = families(:empty).accounts.create!(name: "Theirs", balance: 0, currency: "USD", accountable: Depository.new)
    their_transaction = import_from_bank("2", merchant: from_bank, account: theirs)

    assert_no_changes -> { from_bank.reload.attributes } do
      assert_equal 1, apply!
    end
    assert_equal from_bank, their_transaction.reload.merchant
  end

  test "the sync of a family looks for brands, unless that is off" do
    assert_enqueued_with(job: MatchMerchantBrandsJob, args: [ @family ]) { Family::Syncer.new(@family).perform_post_sync }

    @family.update!(auto_merge_merchants: false)
    assert_no_enqueued_jobs(only: MatchMerchantBrandsJob) { Family::Syncer.new(@family).perform_post_sync }
  end

  test "the job can stop halfway and go on" do
    transactions = [ "MC DONALDS", "MCDONALDS 0423" ].map { |name| import_from_bank(name, merchant: bank_merchant(name)) }
    applied = 0
    MerchantAlias::ExistingTransactions.any_instance.stubs(:apply!).with { (applied += 1) < 2 || raise(Interrupt) }.returns(0)
    assert_raises(Interrupt) { apply! }
    MerchantAlias::ExistingTransactions.any_instance.unstub(:apply!)

    MatchMerchantBrandsJob.perform_now(@family)
    assert_equal [ @own, @own ], transactions.map { |transaction| transaction.reload.merchant }
  end

  private
    def apply!
      Merchant::BrandMatcher.new(@family.reload).apply!
    end
end
