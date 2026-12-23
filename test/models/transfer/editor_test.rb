require "test_helper"

class Transfer::EditorTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    outflow = create_transaction(account: accounts(:depository), amount: 320, category: categories(:food_and_drink))
    inflow = create_transaction(account: accounts(:credit_card), amount: -320)
    @transfer = Transfer.create!(
      outflow_transaction: outflow.transaction, inflow_transaction: inflow.transaction,
      status: "confirmed", notes: "Before"
    )
    @editor = Transfer::Editor.new(@transfer)
  end

  test "changes only the details it is given" do
    @editor.update_details!(notes: "After")

    assert_equal "After", @transfer.reload.notes
    assert_equal categories(:food_and_drink), @transfer.outflow_transaction.category

    @editor.update_details!(category_id: nil)

    assert_equal "After", @transfer.reload.notes
    assert_nil @transfer.outflow_transaction.category
  end

  test "a chosen category is locked as the user's, on the outflow only" do
    @editor.update_details!(category_id: categories(:subcategory).id)

    assert_equal categories(:subcategory), @transfer.outflow_transaction.reload.category
    assert @transfer.outflow_transaction.locked?(:category_id)
    assert_nil @transfer.inflow_transaction.reload.category
  end

  test "tags both sides and locks the choice" do
    @editor.update_tags!([ tags(:one).id ])

    [ @transfer.outflow_transaction, @transfer.inflow_transaction ].each do |transaction|
      assert_equal [ tags(:one).id ], transaction.reload.tag_ids
      assert transaction.locked?(:tag_ids)
    end
  end
end
