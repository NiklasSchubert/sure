require "test_helper"

class Transaction::PendingDuplicateMergerTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @account = accounts(:depository)
    @pending_entry = create_pending_transaction(amount: 10)
    @posted_entry = create_transaction(account: @account, amount: 12)
    @merger = Transaction::PendingDuplicateMerger.new(@pending_entry.transaction)
  end

  test "merges into the picked transaction instead of the suggested one" do
    suggested = create_transaction(account: @account, amount: 10)
    @pending_entry.transaction.update!(
      extra: @pending_entry.transaction.extra.merge("potential_posted_match" => { "entry_id" => suggested.id })
    )

    assert @merger.merge_with(@posted_entry)

    assert_not Entry.exists?(@pending_entry.id)
    assert @posted_entry.reload.user_modified?
    assert_not suggested.reload.user_modified?
  end

  test "keeps the pick when the merge is refused" do
    @pending_entry.transaction.stubs(:merge_with_duplicate!).returns(false)

    assert_not @merger.merge_with(@posted_entry)

    match = @pending_entry.transaction.reload.extra["potential_posted_match"]
    assert_equal @posted_entry.id, match["entry_id"]
    assert_equal "manual_match", match["reason"]
  end

  private

    def create_pending_transaction(attributes)
      create_transaction(account: @account, **attributes).tap do |entry|
        entry.transaction.update!(extra: { "simplefin" => { "pending" => true } })
      end
    end
end
