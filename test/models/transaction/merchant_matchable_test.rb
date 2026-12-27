require "test_helper"

class Transaction::MerchantMatchableTest < ActiveSupport::TestCase
  include EntriesTestHelper, MerchantAliasTestHelper, ProviderTestHelper

  setup do
    @family = families(:dylan_family)
    @netflix = merchants(:netflix)
    @bank_netflix = bank_merchant("NETFLIX.COM 8812")
  end

  test "after a merge new transactions from the bank get the merchant that stayed" do
    merge_merchants(@bank_netflix, into: @netflix)

    transaction = import_from_bank("new", merchant: @bank_netflix)
    assert_equal @netflix, transaction.merchant
    assert transaction.merchant_match.current?
    assert_equal @bank_netflix.id, transaction.merchant_match.original_merchant_id
  end

  test "syncing again changes nothing, also when the name is forgotten" do
    rule = add_rule("contains", "netflix", @netflix)
    transaction = import_from_bank("new", merchant: @bank_netflix)
    before = import_state(transaction)

    import_from_bank("new", merchant: @bank_netflix)
    assert_equal before, import_state(transaction)

    rule.destroy!
    import_from_bank("new", merchant: @bank_netflix)
    assert_equal before, import_state(transaction)
  end

  test "a new rule leaves transactions that are already there to the preview" do
    with_merchant = import_from_bank("with", merchant: @bank_netflix)
    by_name = import_from_bank("by_name", name: "NETFLIX")
    add_rule("contains", "netflix", @netflix)
    import_from_bank("with", merchant: @bank_netflix)
    import_from_bank("by_name", name: "NETFLIX")

    assert_equal [ @bank_netflix, nil ], [ with_merchant, by_name ].map { |transaction| transaction.reload.merchant }
  end

  test "deleting the matched merchant brings the bank's back" do
    add_rule("exact", "unrelated", merchants(:amazon))
    target = @family.merchants.create!(name: "Films")
    add_rule("contains", "netflix", target)
    matched = import_from_bank("matched", merchant: @bank_netflix)
    target.destroy!
    assert_nil matched.reload.merchant

    import_from_bank("matched", merchant: @bank_netflix)
    assert_equal @bank_netflix, matched.reload.merchant
    assert_nil matched.merchant_match
  end

  test "so does deleting the merchant a rule replaced the match with, but not clearing it" do
    target = @family.merchants.create!(name: "Films")
    add_rule("contains", "netflix", @netflix)
    deleted, cleared, locked = %w[deleted cleared locked].map do |id|
      import_from_bank(id, merchant: @bank_netflix).tap { |transaction| transaction.enrich_attribute(:merchant_id, target.id, source: "rule") }
    end
    [ cleared, locked ].each { |transaction| transaction.update!(merchant: nil) }
    locked.lock_attr!(:merchant_id)
    target.destroy!

    %w[deleted cleared locked].each { |id| import_from_bank(id, merchant: @bank_netflix) }
    assert_equal [ @netflix, nil, nil ], [ deleted, cleared, locked ].map { |transaction| transaction.reload.merchant }
  end

  test "without names nothing extra is read, and with them they are read once" do
    adapter = Account::ProviderImportAdapter.new(accounts(:depository))
    import = ->(id) do
      adapter.import_transaction(external_id: id, amount: 12, currency: "USD", date: Date.current, name: id, source: "simplefin", merchant: @bank_netflix)
    end
    Transaction.any_instance.expects(:merchant_match).never
    queries = capture_sql_queries { %w[a b c].each(&import) }
    Transaction.any_instance.unstub(:merchant_match)
    assert_equal 1, queries.count { |sql| sql.include?('FROM "merchant_aliases"') }

    add_rule("contains", "netflix", @netflix)
    adapter = Account::ProviderImportAdapter.new(accounts(:depository))
    queries = capture_sql_queries { %w[d e f].each(&import) }
    assert_equal 1, queries.count { |sql| sql.include?('FROM "merchant_aliases"') }
  end

  test "when the bank reports another merchant that one counts" do
    add_rule("contains", "netflix", @netflix)
    transaction = import_from_bank("new", merchant: @bank_netflix)
    spotify = bank_merchant("Spotify")

    import_from_bank("new", merchant: spotify)
    assert_equal spotify, transaction.reload.merchant
    assert_nil transaction.merchant_match

    import_from_bank("new", merchant: @bank_netflix)
    assert_equal @netflix, transaction.reload.merchant
  end

  test "never overwrites the merchant a person or a rule chose" do
    add_rule("contains", "netflix", @netflix)
    chosen = merchants(:amazon)
    by_person = import_from_bank("person", merchant: @bank_netflix)
    by_person.update!(merchant: chosen)
    by_person.lock_attr!(:merchant_id)
    by_rule = import_from_bank("rule", merchant: @bank_netflix)
    by_rule.enrich_attribute(:merchant_id, chosen.id, source: "rule")
    named_later = import_from_bank("named_later", merchant: bank_merchant("Card terminal"))
    named_later.enrich_attribute(:merchant_id, chosen.id, source: "rule")

    %w[person rule named_later].each { |id| import_from_bank(id, merchant: @bank_netflix) }
    [ by_person, by_rule, named_later ].each { |transaction| assert_equal chosen, transaction.reload.merchant }
  end

  test "undoing one transaction holds against the next sync, applying the rule and the AI" do
    rule = add_rule("contains", "netflix", @netflix)
    with_merchant = import_from_bank("with", merchant: @bank_netflix)
    by_name = import_from_bank("by_name", name: "NETFLIX")

    assert with_merchant.merchant_match.undo!
    assert by_name.merchant_match.undo!
    assert_not with_merchant.merchant_match.current?
    assert_not with_merchant.merchant_match.undo!

    import_from_bank("with", merchant: @bank_netflix)
    import_from_bank("by_name", name: "NETFLIX")
    rule.existing_transactions(users(:family_admin)).apply!
    assert_equal [ @bank_netflix, nil ], [ with_merchant, by_name ].map { |transaction| transaction.reload.merchant }
    assert by_name.locked?(:merchant_id)
  end

  test "a transfer gets no merchant from its name" do
    add_rule("contains", "netflix", @netflix)

    assert_nil import_from_bank("transfer", name: "To Netflix", kind: "funds_movement").merchant
    assert_equal @netflix, import_from_bank("payment", name: "To Netflix").merchant
  end

  test "a booked payment still finds its pending one, matched before or after the rule" do
    pending = { "simplefin" => { "pending" => true } }
    unmatched = import_from_bank("pending_1", merchant: @bank_netflix, amount: 50, name: "Hold A", extra: pending)
    add_rule("contains", "netflix", @netflix)
    booked = import_from_bank("booked_1", merchant: @bank_netflix, amount: 55, name: "Payment B")
    assert_equal @netflix, booked.merchant
    assert_equal booked.entry.id, unmatched.reload.extra.dig("potential_posted_match", "entry_id")

    matched = import_from_bank("pending_2", merchant: @bank_netflix, amount: 500, name: "Hold C", extra: pending)
    booked = import_from_bank("booked_2", merchant: @bank_netflix, amount: 550, name: "Payment D")
    assert_equal booked.entry.id, matched.reload.extra.dig("potential_posted_match", "entry_id")
  end

  test "the AI uses the family's merchant instead of adding the merged one again" do
    merge_merchants(@family.merchants.create!(name: "Netflix Intl"), into: @netflix)
    transaction = create_transaction(name: "NFLX").transaction
    detect("Netflix Intl", "netflix.example", transaction)

    assert_equal @netflix, transaction.reload.merchant
    assert_equal "Netflix Intl", transaction.merchant_match.original_merchant_name
    assert transaction.locked?(:merchant_id)
    assert_not @family.merchants.exists?(name: "Netflix Intl")
  end

  test "undoing a rule lets the AI's matches go, and a later run locks no blank merchant" do
    rule = add_rule("contains", "netflix", @netflix)
    transaction = create_transaction(name: "NFLX").transaction
    detect("Netflix Intl", "netflix.example", transaction)
    assert transaction.reload.locked?(:merchant_id)

    assert_equal 1, rule.existing_transactions(users(:family_admin)).undo!
    assert_nil transaction.reload.merchant
    assert_not transaction.locked?(:merchant_id)

    detect("Netflix Intl", "netflix.example", transaction)
    assert_nil transaction.reload.merchant
    assert_not transaction.locked?(:merchant_id)
  end

  test "the AI also follows the name of a known merchant it finds by its website" do
    @bank_netflix.update!(website_url: "netflix.example")
    merge_merchants(@bank_netflix, into: @netflix)
    transaction = create_transaction(name: "NFLX").transaction
    detect("Nflx Streaming", "netflix.example", transaction)

    assert_equal @netflix, transaction.reload.merchant
    assert_equal @bank_netflix.id, transaction.merchant_match.original_merchant_id
  end

  test "copying from similar transactions uses the merchant the name stands for" do
    family = Family.create!(name: "Similar family")
    account = family.accounts.create!(name: "Similar", balance: 0, currency: "USD", accountable: Depository.new)
    kept = family.merchants.create!(name: "Kept")
    2.times { create_transaction(account: account, name: "NETFLIX.COM 8812", merchant: @bank_netflix) }
    add_rule("exact", "netflix.com 8812", kept)
    missing = create_transaction(account: account, name: "Netflix com 1203").transaction

    settings = Family::BayesSettings.new(lock_similar_merchants: true)
    assert_equal 1, Family::SimilarMerchantFiller.new(family, settings: settings).fill([ missing.id ])
    assert_equal kept, missing.reload.merchant
    assert_not missing.locked?(:merchant_id)
  end

  private
    def import_state(transaction)
      transaction.reload
      [ transaction.merchant_id, transaction.updated_at, transaction.data_enrichments.order(:id).map(&:attributes) ]
    end

    def detect(business_name, business_url, transaction)
      detected = Provider::LlmConcept::AutoDetectedMerchant.new(
        transaction_id: transaction.id, business_name: business_name, business_url: business_url
      )
      provider = mock
      provider.stubs(:auto_detect_merchants).returns(provider_success_response([ detected ]))
      Provider::Registry.stubs(:preferred_llm_provider).returns(provider)
      Family::AutoMerchantDetector.new(@family, transaction_ids: [ transaction.id ]).auto_detect
    end
end
