require "test_helper"

class MerchantAlias::ExistingTransactionsTest < ActiveSupport::TestCase
  include EntriesTestHelper, MerchantAliasTestHelper

  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
    @netflix = merchants(:netflix)
    @bank_netflix = bank_merchant("NETFLIX.COM 8812")
    @by_merchant = import_from_bank("by_merchant", merchant: @bank_netflix)
    @by_name = import_from_bank("by_name", name: "PAYPAL *NETFLIX")
    @rule = add_rule("contains", "netflix", @netflix)
  end

  def existing(user = @user)
    MerchantAlias::ExistingTransactions.new(@rule, user: user)
  end

  test "changes what the preview lists and says why" do
    assert_equal [ @by_merchant, @by_name ].sort_by(&:id), existing.matching.sort_by(&:id)

    assert_equal 2, existing.apply!
    assert_equal [ @netflix, @netflix ], [ @by_merchant, @by_name ].map { |transaction| transaction.reload.merchant }
    assert_empty existing.matching

    match = @by_merchant.merchant_match
    assert match.current?
    assert_equal [ "contains", "netflix", "merchant_name", @bank_netflix.id, "NETFLIX.COM 8812" ],
                 [ match.match_kind, match.name, match.matched_on, match.original_merchant_id, match.original_merchant_name ]
    assert_equal "transaction_name", @by_name.merchant_match.matched_on
  end

  test "leaves alone what a person or a rule decided" do
    @rule.destroy!
    locked = import_from_bank("locked", merchant: @bank_netflix)
    locked.lock_attr!(:merchant_id)
    by_rule = import_from_bank("rule")
    by_rule.enrich_attribute(:merchant_id, @bank_netflix.id, source: "rule")
    merged = import_from_bank("merged", merchant: bank_merchant("Hulu"))
    merge_merchants(bank_merchant("Hulu"), into: @bank_netflix, family: @family)
    unlinked = import_from_bank("unlinked", name: "Netflix", merchant: bank_merchant("Gone"))
    bank_merchant("Gone").unlink_from_family(@family)
    transfer = create_transaction(name: "Netflix", kind: "funds_movement").transaction
    @rule = add_rule("contains", "netflix", @netflix)

    assert_equal [ @by_merchant, @by_name ].sort_by(&:id), existing.matching.sort_by(&:id)
    existing.apply!
    [ locked, by_rule, merged ].each { |transaction| assert_equal @bank_netflix, transaction.reload.merchant }
    [ unlinked, transfer ].each { |transaction| assert_nil transaction.reload.merchant }
  end

  test "an edit of something else does not keep a bank's merchant" do
    [ @by_merchant, @by_name ].each do |transaction|
      transaction.update!(category: categories(:income))
      transaction.lock_saved_attributes!
      transaction.entry.mark_user_modified!
    end

    assert_equal 2, existing.apply!
  end

  test "a merchant that was cleared or unlinked on purpose stays away" do
    @by_merchant.entry.update!(entryable_attributes: { id: @by_merchant.id, merchant_id: nil })
    @by_merchant.entry.lock_saved_attributes!
    @by_merchant.entry.mark_user_modified!
    gone = bank_merchant("Gone")
    from_bank = import_from_bank("from_bank", name: "Netflix 1", merchant: gone)
    from_file = create_transaction(name: "Netflix 2", merchant: gone).transaction
    assert_empty from_file.data_enrichments
    gone.unlink_from_family(@family)

    assert_equal [ nil ], [ @by_merchant, from_bank, from_file ].map { |transaction| transaction.reload.merchant }.uniq
    assert_equal [ @by_name ], existing.matching.to_a
  end

  test "a lock of the AI or of similar transactions does not keep the merchant, and is back after undoing" do
    @by_merchant.enrich_attribute(:merchant_id, bank_merchant("Netflix by AI").id, source: "ai")
    @by_merchant.lock_attr!(:merchant_id)
    @by_name.enrich_attribute(:merchant_id, @bank_netflix.id, source: "similar", metadata: { locked_by_similar: true })
    @by_name.lock_attr!(:merchant_id)

    assert_equal 2, existing.apply!
    @rule.update!(merchant: merchants(:amazon))
    assert_equal 2, existing.apply!

    assert_equal 2, existing.undo!
    assert_equal [ "Netflix by AI", @bank_netflix.name ], [ @by_merchant, @by_name ].map { |transaction| transaction.reload.merchant.name }
    assert @by_merchant.locked?(:merchant_id)
    assert @by_name.locked?(:merchant_id)

    existing.apply!
    @by_merchant.reload.merchant_match.undo!
    assert_equal [ @by_name ], existing.tap(&:undo!).then { existing.matching.to_a }
  end

  test "a merchant set again by hand after the AI counts as the user's" do
    @by_merchant.enrich_attribute(:merchant_id, bank_merchant("Netflix by AI").id, source: "ai")
    @by_merchant.update!(merchant: nil)
    @by_merchant.update!(merchant: bank_merchant("Netflix by AI"))
    @by_merchant.lock_attr!(:merchant_id)

    assert_equal [ @by_name ], existing.matching.to_a
  end

  test "a rule on the merchant of a merge keeps what the bank reported first" do
    merged = bank_merchant("Movie Service 17")
    merge_merchants(merged, into: @netflix)
    before_rule = import_from_bank("before_rule", merchant: merged)
    assert_equal @netflix, before_rule.merchant
    amazon = merchants(:amazon)
    @rule = add_rule("exact", @netflix.name, amazon)
    resync = -> { %w[before_rule after_rule].map { |id| import_from_bank(id, merchant: merged).merchant } }

    assert_includes existing.matching, before_rule
    existing.apply!
    assert_equal merged.id, before_rule.reload.merchant_match.original_merchant_id
    assert_equal [ amazon, amazon ], resync.call
    assert_equal [ amazon, amazon ], resync.call

    existing.undo!
    assert_equal @netflix, before_rule.reload.merchant
    assert_equal [ @netflix, @netflix ], resync.call

    assert_includes existing.matching, before_rule
    existing.apply!
    match = before_rule.reload.merchant_match
    assert_equal [ merged.id, @netflix.id ], [ match.original_merchant_id, match.via_merchant_id ]
    @rule.destroy!
    assert_equal [ amazon, amazon ], resync.call

    assert match.undo!
    assert_equal @netflix, before_rule.reload.merchant
  end

  test "undoing goes back to the bank's merchant when the one of the merge is gone" do
    merged = bank_merchant("Movie Service 17")
    films = @family.merchants.create!(name: "Films")
    merge_merchants(merged, into: films)
    @rule = add_rule("exact", "Films", merchants(:amazon))
    transaction = import_from_bank("new", merchant: merged)
    assert_equal merchants(:amazon), transaction.merchant
    films.destroy!

    existing.undo!
    assert_equal merged, transaction.reload.merchant
  end

  test "lists only what new transactions with the same name would get" do
    existing.apply!
    second = add_rule("exact", @netflix.name, merchants(:amazon))

    assert_empty second.existing_transactions(@user).matching
    assert_equal @netflix, import_from_bank("new", merchant: @bank_netflix).merchant
  end

  test "only touches accounts the user may change" do
    member = users(:family_member)
    account = accounts(:depository)
    AccountShare.where(account: account, user: member).delete_all
    assert_empty existing(member).matching

    share = AccountShare.create!(account: account, user: member, permission: "read_only")
    assert_empty existing(member).matching

    share.update!(permission: "read_write")
    assert_equal 2, existing(member).matching.count
  end

  test "undoing gives back the original merchants, except where someone changed them" do
    changed = import_from_bank("changed", merchant: @bank_netflix)
    changed_back = import_from_bank("changed_back", merchant: @bank_netflix)
    assert_equal @netflix, changed.merchant
    changed.update!(merchant: merchants(:amazon))
    changed_back.update!(merchant: merchants(:amazon))
    changed_back.update!(merchant: @netflix)
    existing.apply!

    assert_equal 2, existing.undo!
    assert_equal @bank_netflix, @by_merchant.reload.merchant
    assert_nil @by_name.reload.merchant
    assert_equal merchants(:amazon), changed.reload.merchant
    assert_equal @netflix, changed_back.reload.merchant
    assert_equal 0, existing.undo!
  end

  test "undoing leaves no merchant when the original one is gone" do
    own = @family.merchants.create!(name: "Netflix old")
    @by_merchant.update!(merchant: own)
    existing.apply!
    own.destroy!

    existing.undo!
    assert_nil @by_merchant.reload.merchant
  end

  test "after undoing everything the next sync does not match again, but applying does" do
    existing.apply!
    existing.undo!

    import_from_bank("by_merchant", merchant: @bank_netflix)
    import_from_bank("by_name", name: "PAYPAL *NETFLIX")
    assert_equal [ @bank_netflix, nil ], [ @by_merchant, @by_name ].map { |transaction| transaction.reload.merchant }

    assert_equal 2, existing.apply!
    assert @by_merchant.reload.merchant_match.current?
  end

  test "after undoing everything another spelling from the bank is not matched either" do
    existing.apply!
    existing.undo!
    respelled = bank_merchant("NETFLIX.COM 9999")

    import_from_bank("by_merchant", merchant: respelled)
    import_from_bank("by_name", merchant: respelled)
    assert_equal [ respelled, respelled ], [ @by_merchant, @by_name ].map { |transaction| transaction.reload.merchant }
    assert_equal @netflix, import_from_bank("new", merchant: respelled).merchant
  end
end
