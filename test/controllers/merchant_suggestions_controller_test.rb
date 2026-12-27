require "test_helper"

class MerchantSuggestionsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper, EntriesTestHelper, MerchantAliasTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
    @rewe = @family.merchants.create!(name: "Rewe")
    @branch = bank_merchant("REWE Berlin Mitte")
    @transaction = import_from_bank("1", merchant: @branch)
    @answer = { merchant_id: @branch.id, suggested_id: @rewe.id }
  end

  test "the merchants page loads the questions" do
    get family_merchants_path
    assert_select "turbo-frame#merchant_suggestions[src=?]", merchant_suggestions_path

    get merchant_suggestions_path
    assert_select "[data-testid=merchant-suggestion]", text: /REWE Berlin Mitte.*Probably Rewe\. Merge\?/m, count: 1
  end

  test "merging answers the question" do
    post merge_merchant_suggestions_path(@answer)

    assert_redirected_to family_merchants_path
    assert_equal @rewe, @transaction.reload.merchant
    get merchant_suggestions_path
    assert_select "[data-testid=merchant-suggestion]", count: 0
  end

  test "declining answers the question" do
    post reject_merchant_suggestions_path(@answer.merge(return_to: transactions_path))

    assert_redirected_to transactions_path
    assert_equal @branch, @transaction.reload.merchant
    get merchant_suggestions_path
    assert_select "[data-testid=merchant-suggestion]", count: 0
  end

  test "another merchant can be chosen" do
    bakery = @family.merchants.create!(name: "Bakery")
    get choose_merchant_suggestions_path(@answer)
    assert_response :success
    assert_select "input[name=merchant_id][value=?]", @branch.id

    post merge_merchant_suggestions_path(@answer.merge(target_id: bakery.id))
    assert_equal bakery, @transaction.reload.merchant
  end

  test "the merchants to choose from load their logos at once" do
    [ merchants(:netflix), merchants(:amazon) ].each { |merchant| merchant.update_columns(website_domain: "#{merchant.id}.example") }

    assert_queries_match(/FROM "website_logos"/, count: 1) { get choose_merchant_suggestions_path(@answer) }
  end

  test "asks first when merging deletes a merchant of the family" do
    get merchant_suggestions_path
    assert_select "[data-turbo-confirm]", count: 0

    @family.merchants.create!(name: "Rewe Hamburg")
    get merchant_suggestions_path
    assert_select "[data-turbo-confirm]", count: 1
  end

  test "answers about merchants that are gone or of others change nothing" do
    theirs = families(:empty).merchants.create!(name: "Rewe")
    [ { suggested_id: theirs.id }, { merchant_id: "gone" }, { target_id: theirs.id }, { target_id: @branch.id } ].each do |change|
      post merge_merchant_suggestions_path(@answer.merge(change))
      assert_equal I18n.t("merchant_suggestions.not_found"), flash[:alert]
    end
    assert_equal @branch, @transaction.reload.merchant
  end

  test "a merchant deleted while merging is reported as gone" do
    [ ActiveRecord::RecordNotFound, ActiveRecord::InvalidForeignKey, Merchant::Merger::UnauthorizedMerchantError ].each do |error|
      Merchant::Merger.any_instance.stubs(:merge!).raises(error)
      post merge_merchant_suggestions_path(@answer)

      assert_redirected_to family_merchants_path
      assert_equal "That merchant no longer exists", flash[:alert]
    end
  end

  test "says that merging cannot be undone" do
    [ merchant_suggestions_path, choose_merchant_suggestions_path(@answer) ].each do |path|
      get path
      assert_match "Merging applies to the whole family and cannot be undone.", response.body
    end
  end

  test "a transaction hints at the question about its merchant" do
    get transaction_path(@transaction.entry)
    assert_select "turbo-frame[src=?]", transaction_merchant_suggestion_path(@transaction.entry)
    get transaction_merchant_suggestion_path(@transaction.entry)
    assert_select "[data-testid=merchant-suggestion]", count: 1

    get transaction_merchant_suggestion_path(import_from_bank("2", merchant: bank_merchant("Bakery")).entry)
    assert_response :success
    assert_select "[data-testid=merchant-suggestion]", count: 0
  end

  test "members may answer, guests are not asked" do
    sign_in users(:family_member)
    get merchant_suggestions_path
    assert_select "[data-testid=merchant-suggestion]", count: 1

    sign_in family_guest
    get family_merchants_path
    assert_select "turbo-frame#merchant_suggestions", count: 0
    get merchant_suggestions_path
    assert_redirected_to accounts_path
    post merge_merchant_suggestions_path(@answer)
    post reject_merchant_suggestions_path(@answer)
    patch merchant_matching_path, params: { auto_merge: "0" }
    assert_equal [ @branch, true, 0 ], [ @transaction.reload.merchant, @family.reload.auto_merge_merchants?, @family.rejected_merchant_merges.count ]
  end

  test "the automatic part can be switched, and on starts it" do
    get family_merchants_path
    assert_select "input[type=checkbox][name=auto_merge][checked]"

    assert_no_enqueued_jobs(only: MatchMerchantBrandsJob) { patch merchant_matching_path, params: { auto_merge: "0" } }
    assert_not @family.reload.auto_merge_merchants?
    get family_merchants_path
    assert_select "input[type=checkbox][name=auto_merge]:not([checked])"

    assert_enqueued_with(job: MatchMerchantBrandsJob, args: [ @family ]) { patch merchant_matching_path, params: { auto_merge: "1" } }
    assert @family.reload.auto_merge_merchants?
  end

  test "a transaction says that a known spelling was recognized" do
    transaction = import_from_bank("2", merchant: bank_merchant("REWE SAGT DANKE 123"))
    Merchant::BrandMatcher.new(@family).apply!

    get transaction_path(transaction.entry)
    assert_select "[data-testid=merchant-match]", text: /Replaces "REWE SAGT DANKE 123", a known spelling of this brand/
  end
end
