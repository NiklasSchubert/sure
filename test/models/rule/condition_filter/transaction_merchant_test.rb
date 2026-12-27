require "test_helper"

class Rule::ConditionFilter::TransactionMerchantTest < ActiveSupport::TestCase
  include EntriesTestHelper, MerchantAliasTestHelper

  setup do
    @family = families(:dylan_family)
    @filter = Rule::ConditionFilter::TransactionMerchant.new(@family.rules.new(resource_type: "transaction"))
    @netflix = merchants(:netflix)
    @bank_netflix = bank_merchant("NETFLIX.COM 8812")
    add_rule("contains", "netflix", @netflix)
    @matched = import_from_bank("matched", merchant: @bank_netflix)
    @blank = import_from_bank("blank")
  end

  test "equal and not equal also go by the merchant a matched payment was reported under" do
    assert_equal [ true, true, false ], [ @bank_netflix, @netflix, merchants(:amazon) ].map { |merchant| found?("=", merchant) }
    assert_equal [ false, false, true ], [ @bank_netflix, @netflix, merchants(:amazon) ].map { |merchant| found?("!=", merchant) }
    assert_equal [ false, true ], [ found?("=", @netflix, @blank), found?("!=", @netflix, @blank) ]
  end

  test "a match that was undone or changed no longer counts" do
    @matched.update!(merchant: merchants(:amazon))

    assert_not found?("=", @bank_netflix)
    assert found?("!=", @bank_netflix)
  end

  test "empty only means without a merchant" do
    assert_equal [ false, true ], [ found?("is_null", nil), found?("is_null", nil, @blank) ]
    assert_equal [ true, false ], [ found?("is_not_null", nil), found?("is_not_null", nil, @blank) ]
    assert_not found?("=", nil, @blank)
  end

  private
    def found?(operator, merchant, transaction = @matched)
      @filter.apply(@filter.prepare(@family.transactions), operator, merchant&.id).exists?(id: transaction.id)
    end
end
