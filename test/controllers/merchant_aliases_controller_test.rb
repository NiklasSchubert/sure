require "test_helper"

class MerchantAliasesControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper, MerchantAliasTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
    @netflix = merchants(:netflix)
    @bank_netflix = bank_merchant("NETFLIX.COM 8812")
    @existing = import_from_bank("existing", merchant: @bank_netflix)
  end

  test "the merchants page lists the rules, and guests cannot change them" do
    rule = add_rule("contains", "netflix", @netflix)

    get family_merchants_path
    assert_select "td", text: 'Name contains "netflix"'
    assert_select "a[href=?]", edit_merchant_alias_path(rule)

    sign_in family_guest
    get family_merchants_path
    assert_select "td", text: 'Name contains "netflix"'
    assert_select "a[href=?]", edit_merchant_alias_path(rule), count: 0
    assert_select "a[href=?]", new_merchant_alias_path, count: 0
  end

  test "a new rule leads to the preview, applying and undoing" do
    get new_merchant_alias_path
    assert_response :success

    save_new_rule(name: "netflix")
    rule = @family.merchant_aliases.sole
    assert_equal [ "contains", "netflix", @netflix, "user" ], [ rule.match_kind, rule.name, rule.merchant, rule.origin ]
    assert_redirected_to merchant_alias_existing_transactions_path(rule)
    assert_equal @bank_netflix, @existing.reload.merchant

    follow_redirect!
    assert_select "td", text: "NETFLIX.COM 8812"
    post merchant_alias_existing_transactions_path(rule)
    assert_equal "1 transaction changed", flash[:notice]
    assert_equal @netflix, @existing.reload.merchant

    get merchant_alias_existing_transactions_path(rule)
    assert_select "p", text: "1 transaction has its merchant because of this rule."
    delete merchant_alias_existing_transactions_path(rule)
    assert_equal @bank_netflix, @existing.reload.merchant
  end

  test "the merchants to choose from load their logos at once" do
    [ @netflix, merchants(:amazon) ].each { |merchant| merchant.update_columns(website_domain: "#{merchant.id}.example") }

    assert_queries_match(/FROM "website_logos"/, count: 1) { get new_merchant_alias_path }
  end

  test "a rule for nothing that is already there leads back to the list" do
    save_new_rule(name: "spotify")

    assert_redirected_to family_merchants_path
  end

  test "says what is wrong with a rule" do
    add_rule("contains", "netflix", @netflix)
    foreign = families(:empty).merchants.create!(name: "Foreign")

    [ { name: "NETFLIX" }, { name: " " }, { name: "x", match_kind: "regex" }, { name: "x", merchant_id: foreign.id } ].each do |invalid|
      assert_no_difference("MerchantAlias.count") { save_new_rule(**invalid) }
      assert_response :unprocessable_entity
      assert_select ".text-destructive"
    end
  end

  test "editing a remembered merge makes it a rule of the user" do
    merge_merchants(@bank_netflix, into: @netflix)
    remembered = @family.merchant_aliases.sole

    get edit_merchant_alias_path(remembered)
    assert_response :success
    patch merchant_alias_path(remembered), params: { merchant_alias: { match_kind: "starts_with", name: "netflix.com", merchant_id: @netflix.id } }
    assert_equal [ "starts_with", "netflix.com", "user" ], remembered.reload.then { |rule| [ rule.match_kind, rule.normalized_name, rule.origin ] }
  end

  test "deleting a rule keeps past matches unless the user wants them undone" do
    [ [ {}, @netflix ], [ { undo: "1" }, @bank_netflix ] ].each do |params, expected|
      rule = add_rule("contains", "netflix", @netflix)
      rule.existing_transactions(@user).apply!
      get new_merchant_alias_deletion_path(rule)
      assert_select "input[name=undo]"

      delete merchant_alias_path(rule), params: params
      assert_redirected_to family_merchants_path
      assert_equal expected, @existing.reload.merchant
      assert_empty @family.merchant_aliases.reload
      @existing.update!(merchant: @bank_netflix)
    end
  end

  test "guests can neither see the preview nor change anything" do
    rule = add_rule("contains", "netflix", @netflix)
    sign_in family_guest

    assert_no_difference "MerchantAlias.count" do
      save_new_rule(name: "spotify")
      assert_redirected_to accounts_path
      patch merchant_alias_path(rule), params: { merchant_alias: { match_kind: "exact", name: "x", merchant_id: @netflix.id } }
      delete merchant_alias_path(rule)
      get merchant_alias_existing_transactions_path(rule)
      assert_redirected_to accounts_path
      post merchant_alias_existing_transactions_path(rule)
    end
    assert_equal "netflix", rule.reload.name
    assert_equal @bank_netflix, @existing.reload.merchant
  end

  test "rules of other families are not found" do
    theirs = add_rule("contains", "theirs", families(:empty).merchants.create!(name: "Theirs"))

    get edit_merchant_alias_path(theirs)
    assert_response :not_found
    delete merchant_alias_path(theirs)
    assert_response :not_found
    post merchant_alias_existing_transactions_path(theirs)
    assert_response :not_found
  end

  test "a remembered merge only becomes a rule when something changes" do
    MerchantAlias.remember_merge!(@family, sources: [ bank_merchant("Movie Service") ], target: @netflix)
    merged = @family.merchant_aliases.find_by!(origin: "merge")
    unchanged = { match_kind: "exact", name: "Movie Service", merchant_id: @netflix.id }

    { unchanged => "merge", unchanged.merge(match_kind: "contains") => "user" }.each do |attributes, origin|
      patch merchant_alias_url(merged), params: { merchant_alias: attributes }
      assert_equal origin, merged.reload.origin
    end
  end

  test "the transaction names the merge a rule went on from" do
    MerchantAlias.remember_merge!(@family, sources: [ bank_merchant("Movie Service") ], target: merchants(:netflix))
    add_rule("exact", merchants(:netflix).name, merchants(:amazon))
    transaction = import_from_bank("via", merchant: bank_merchant("Movie Service"))

    get transaction_url(transaction.entry)
    assert_select "[data-testid=merchant-match] p", text: 'Replaces "Movie Service", which was merged into "Netflix".'
  end

  test "the transaction says why, and undoing it there gives the merchant back" do
    add_rule("contains", "netflix", @netflix)
    entry = import_from_bank("new", merchant: @bank_netflix).entry

    get transaction_path(entry)
    assert_select "[data-testid=merchant-match]", text: /Replaces "NETFLIX.COM 8812", which contains "netflix"/
    delete transaction_merchant_match_path(entry)
    assert_equal @bank_netflix, entry.reload.transaction.merchant

    get transaction_path(entry)
    assert_select "[data-testid=merchant-match]", count: 0
    delete transaction_merchant_match_path(entry)
    assert_equal I18n.t("transaction_merchant_matches.destroy.nothing_to_undo"), flash[:alert]
  end

  test "undoing on a transaction needs the right to change its merchant" do
    add_rule("contains", "netflix", @netflix)
    entry = import_from_bank("new", merchant: @bank_netflix).entry
    member = users(:family_member)
    share = AccountShare.find_or_initialize_by(account: entry.account, user: member)
    share.update!(permission: "read_only")
    sign_in member

    get transaction_path(entry)
    assert_select "[data-testid=merchant-match] a", count: 0
    delete transaction_merchant_match_path(entry)
    assert_equal @netflix, entry.reload.transaction.merchant

    share.update!(permission: "read_write")
    delete transaction_merchant_match_path(entry)
    assert_equal @bank_netflix, entry.reload.transaction.merchant
  end

  private
    def save_new_rule(name:, match_kind: "contains", merchant_id: @netflix.id)
      post merchant_aliases_path, params: { merchant_alias: { match_kind: match_kind, name: name, merchant_id: merchant_id } }
    end
end
