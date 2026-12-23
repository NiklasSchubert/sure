require "test_helper"

class Transaction::CategorizationUndoTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = accounts(:depository)
    @category = categories(:food_and_drink)
    @family.accounts.each { |account| account.entries.delete_all }
    @entry = create_transaction(account: @account, name: "Bakery")
  end

  test "restores category, category lock and sync protection as they were" do
    locked_at = "2026-01-02T03:04:05.000Z"
    cleared_by_user = create_transaction(account: @account, name: "Bakery")
    cleared_by_user.update!(user_modified: true)
    cleared_by_user.transaction.update!(locked_attributes: { "category_id" => locked_at, "tag_ids" => locked_at })
    before = state_of(@entry, cleared_by_user)

    token = categorize(@entry, cleared_by_user)
    assert_not_equal before, state_of(@entry, cleared_by_user)
    result = undo(token)

    assert_equal before, state_of(@entry, cleared_by_user)
    assert_equal [ @entry, cleared_by_user ].map(&:entryable_id).sort, result.restored_ids.sort
    assert_empty result.skipped_ids
  end

  test "leaves a transaction alone whose category was changed again" do
    token = categorize(@entry)
    other_category = categories(:income)
    @entry.reload.transaction.update!(category: other_category)

    result = undo(token)

    assert_equal other_category, @entry.transaction.reload.category
    assert_equal [ @entry.entryable_id ], result.skipped_ids
  end

  test "keeps the sync protection of a transaction edited since" do
    token = categorize(@entry)
    @entry.reload.update!(notes: "Birthday cake")
    @entry.lock_saved_attributes!

    undo(token)

    assert_nil @entry.transaction.reload.category
    assert @entry.reload.user_modified?
    assert @entry.locked?(:notes)
  end

  test "deletes the rule created with it, but not one edited since" do
    rule = create_rule
    token = categorize(@entry, rule: rule)
    assert_not undo(token).rule_kept
    assert_not Rule.exists?(rule.id)

    edited = create_rule
    token = categorize(@entry, rule: edited)
    travel 1.minute
    edited.conditions.first.update!(value: "Baker")
    assert undo(token).rule_kept
    assert Rule.exists?(edited.id)
  end

  test "tells whether the rule has run, deleted or kept" do
    rule = create_rule
    token = categorize(@entry, rule: rule)
    assert_not undo(token).rule_had_run

    [ false, true ].each do |edited|
      rule = create_rule
      token = categorize(@entry, rule: rule)
      rule.rule_runs.create!(execution_type: "scheduled", status: "success", executed_at: Time.current)
      travel 1.minute
      rule.update!(name: "Mine") if edited

      result = undo(token)
      assert result.rule_had_run
      assert_equal edited, result.rule_kept
    end
  end

  test "changes nothing when it fails halfway" do
    rule = create_rule
    token = categorize(@entry, rule: rule)
    Rule.any_instance.stubs(:destroy!).raises(ActiveRecord::RecordNotDestroyed)

    assert_raises(ActiveRecord::RecordNotDestroyed) { undo(token) }

    assert_equal @category, @entry.transaction.reload.category
  end

  test "refuses a token that expired, was altered or belongs to someone else" do
    token = categorize(@entry)

    assert_raises(Transaction::CategorizationUndo::InvalidTokenError) { undo("#{token}x") }
    assert_raises(Transaction::CategorizationUndo::InvalidTokenError) { undo(token, user: users(:family_member)) }
    travel 61.minutes
    assert_raises(Transaction::CategorizationUndo::InvalidTokenError) { undo(token) }
  end

  private

    def categorize(*entries, rule: nil)
      snapshots = Transaction::QuickCategorizer.new(@family, @family.entries)
        .categorize_uncategorized!(entries.map(&:entryable_id), @category)
      Transaction::CategorizationUndo.token_for(user: @user, category: @category, snapshots: snapshots, rule: rule)
    end

    def undo(token, user: @user)
      Transaction::CategorizationUndo.from_token(token, user: user, entries: @family.entries).apply!
    end

    def create_rule
      Rule.create_from_grouping(@family, "Bakery", @category, transaction_type: "expense")
    end

    def state_of(*entries)
      entries.map do |entry|
        entry = Entry.find(entry.id)
        [ entry.user_modified, entry.locked_attributes, entry.transaction.category_id, entry.transaction.locked_attributes ]
      end
    end
end
