require "application_system_test_case"

class MerchantSuggestionsTest < ApplicationSystemTestCase
  include EntriesTestHelper, MerchantAliasTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @rewe = @user.family.merchants.create!(name: "Rewe")
    @transactions = [ "REWE Berlin Mitte", "REWE Hamburg" ].map { |name| import_from_bank(name, merchant: bank_merchant(name)) }
  end

  test "answering the questions on the merchants page" do
    visit family_merchants_path

    assert_selector "[data-testid=merchant-suggestion]", count: 2
    question("REWE Berlin Mitte").click_on "Merge"
    assert_text "REWE Berlin Mitte was merged into Rewe"
    assert_equal @rewe, @transactions.first.reload.merchant

    question("REWE Hamburg").click_on "Not the same"
    assert_text "you will not be asked again"
    assert_no_selector "[data-testid=merchant-suggestion]"
  end

  test "choosing another merchant" do
    bakery = @user.family.merchants.create!(name: "Bakery")
    visit family_merchants_path

    question("REWE Hamburg").click_on "Choose another"
    within "dialog" do
      click_on "Select merchant..."
      find("[role=option]", text: "Bakery").click
      click_on "Merge"
    end
    assert_text "REWE Hamburg was merged into Bakery"
    assert_equal bakery, @transactions.last.reload.merchant
  end

  test "switching the recognition of brands off" do
    visit family_merchants_path

    find("label[for=auto_merge_merchants]").click
    assert_text "Known brands are no longer recognized"
    assert_not @user.family.reload.auto_merge_merchants?
  end

  test "answering on the transaction" do
    visit transactions_path
    click_on "Card payment", match: :first

    within "dialog" do
      find("summary", text: "DETAILS", match: :first).click
      click_on "Merge"
    end
    assert_text "was merged into Rewe"
  end

  private
    def question(merchant_name)
      find("[data-testid=merchant-suggestion]", text: merchant_name)
    end
end
