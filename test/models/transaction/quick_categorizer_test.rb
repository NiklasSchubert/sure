require "test_helper"

class Transaction::QuickCategorizerTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:dylan_family)
    @account = accounts(:depository)
    @category = categories(:food_and_drink)
    @family.accounts.each { |account| account.entries.delete_all }
    @categorizer = Transaction::QuickCategorizer.new(@family, @family.entries)
  end

  test "categorizes the given entries and counts what is left" do
    chosen = create_transaction(account: @account, name: "Bakery")
    other = create_transaction(account: @account, name: "Bakery")

    assert_equal 1, @categorizer.categorize!([ chosen.id ], @category)

    assert_equal @category, chosen.transaction.reload.category
    assert_nil other.transaction.reload.category
    assert_equal 1, @categorizer.uncategorized_count
    assert_equal [ other ], @categorizer.uncategorized_entries([ chosen.id, other.id ])
  end

  test "leaves entries outside the given relation and split parents alone" do
    outside = create_transaction(account: accounts(:credit_card), name: "Bakery")
    parent = create_transaction(account: @account, name: "Bakery", amount: 100)
    parent.split!([ { name: "Bread", amount: 60 }, { name: "Cake", amount: 40 } ])
    categorizer = Transaction::QuickCategorizer.new(@family, @account.entries)

    assert_equal 0, categorizer.categorize!([ outside.id, parent.id ], @category)

    assert_nil outside.transaction.reload.category
    assert_nil parent.transaction.reload.category
  end
end
