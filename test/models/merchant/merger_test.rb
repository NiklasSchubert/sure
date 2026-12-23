require "test_helper"

class Merchant::MergerTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:dylan_family)
    @target = merchants(:netflix)
    @source = merchants(:amazon)
  end

  # Regression: issue #1977. Merging merchants reassigns merchant_id via
  # update_all; without flagging the entries as user_modified, the next
  # provider sync reverts the merge.
  test "merge! flags reassigned transactions as user_modified" do
    entry = create_transaction(merchant: @source)
    assert_not entry.user_modified?

    Merchant::Merger.new(family: @family, target_merchant: @target, source_merchants: [ @source ]).merge!

    entry.reload
    assert_equal @target.id, entry.entryable.merchant_id, "transaction is reassigned to the target merchant"
    assert entry.user_modified?, "merged transaction's entry must be flagged so provider sync won't revert it"
  end

  test "merge! points the family's rules at the target merchant" do
    rule = @family.rules.build(resource_type: "transaction")
    rule.conditions.build(condition_type: "transaction_merchant", operator: "=", value: @source.id)
    rule.actions.build(action_type: "set_transaction_merchant", value: @source.id)
    rule.save!

    Merchant::Merger.new(family: @family, target_merchant: @target, source_merchants: [ @source ]).merge!

    rule.reload
    assert_equal @target.id, rule.conditions.first.value
    assert_equal @target.id, rule.actions.first.value
  end

  test "merge! points the rows of split rules at the target merchant" do
    other = merchants(:one)
    rows = [ @source.id, other.id, nil ].each_with_index.map do |merchant_id, index|
      { "name" => "Row #{index}", "type" => "percentage", "share" => [ "50", "30", "20" ][index], "merchant_id" => merchant_id }
    end
    rule = @family.rules.build(resource_type: "transaction")
    rule.conditions.build(condition_type: "transaction_name", operator: "like", value: "bundle")
    rule.actions.build(action_type: "split_transaction", value: { splits: rows }.to_json)
    rule.save!

    merge! @source

    action = rule.reload.actions.first
    assert_equal [ rows[0].merge("merchant_id" => @target.id), rows[1], rows[2] ], JSON.parse(action.value)["splits"]
    assert action.valid?
  end

  test "merge! re-takes the notification baseline of an email rule matching the source merchant" do
    target_entry = create_transaction(merchant: @target)
    rule = @family.rules.build(resource_type: "transaction", active: true)
    rule.conditions.build(condition_type: "transaction_merchant", operator: "=", value: @source.id)
    rule.actions.build(action_type: "send_email_notification")
    rule.save!
    assert_not_includes NotificationDelivery.where(rule: rule).pluck(:transaction_id), target_entry.entryable_id

    Merchant::Merger.new(family: @family, target_merchant: @target, source_merchants: [ @source ]).merge!

    assert_includes NotificationDelivery.where(rule: rule).pluck(:transaction_id), target_entry.entryable_id,
      "the target merchant's past transactions must not be emailed as new matches"
  end

  test "merge! does not touch entries of unrelated merchants" do
    other = create_transaction(merchant: @target)
    assert_not other.user_modified?

    Merchant::Merger.new(family: @family, target_merchant: @target, source_merchants: [ @source ]).merge!

    other.reload
    assert_not other.user_modified?, "transactions already on the target are untouched"
  end

  test "merge! moves the bills of every source with their history" do
    synced = ProviderMerchant.create!(name: "Synced Source", source: "plaid")
    create_transaction(merchant: synced)
    bill = create_series(@source, amount: 42, status: "active")
    synced_bill = create_series(synced, amount: 43, status: "active")
    payment = pay(bill)
    price_change = bill.recurring_price_changes.create!(effective_on: Date.current, previous_amount: 40, new_amount: 42, currency: "USD", source: "user")
    rejection = bill.recurring_match_rejections.create!(entry: create_transaction)
    occurrence_ids = bill.recurring_occurrences.order(:id).ids

    merge! @source, synced

    assert_equal [ @target, @target ], [ bill, synced_bill ].map { |series| series.reload.merchant }
    assert_equal occurrence_ids, bill.recurring_occurrences.order(:id).ids
    assert_equal "paid", payment.reload.recurring_occurrence.status
    assert_equal [ bill, bill ], [ price_change, rejection ].map { |record| record.reload.recurring_transaction }
    assert_not Merchant.exists?(@source.id)
    assert Merchant.exists?(synced.id)
  end

  test "merge! keeps bills that were loaded on the source before" do
    bill = recurring_transactions(:inactive_subscription)
    assert_includes @source.recurring_transactions.load, bill

    merge! @source

    assert_equal @target, bill.reload.merchant
  end

  test "merge! leaves other families' bills of a provider merchant alone" do
    synced = ProviderMerchant.create!(name: "Synced Source", source: "plaid")
    create_transaction(merchant: synced)
    other_family = families(:empty)
    account = other_family.accounts.create!(name: "Other", balance: 0, currency: "USD", accountable: Depository.new)
    foreign_bill = create_series(synced, family: other_family, account: account)

    merge! synced

    assert_equal synced, foreign_bill.reload.merchant
  end

  test "merge! moves the same bill on another account or without one" do
    create_series(@target)
    bills = [ create_series(@source, account: accounts(:credit_card)), create_series(@source, account: nil), create_series(@source, account: nil) ]

    merge! @source

    assert_equal [ @target ], bills.map { |bill| bill.reload.merchant }.uniq
  end

  test "merge! changes nothing and names the bill when the target has it too" do
    [ "active", "paused", "inactive" ].each do |status|
      existing = create_series(@target, status: status)
      bill = create_series(@source, name: "Streaming")

      error = assert_conflict { merge! @source }
      [ "Streaming", @target.name, @source.name ].each { |name| assert_includes error.message, name }

      [ existing, bill ].each(&:destroy!)
    end
  end

  test "merge! changes nothing when two sources have the same bill" do
    second_source = merchants(:one)
    create_series(@source)
    create_series(second_source, name: "Streaming")

    error = assert_conflict { merge! @source, second_source }
    [ "Streaming", @source.name, second_source.name ].each { |name| assert_includes error.message, name }
  end

  test "merge! counts a recurring transfer between the same accounts as the same bill" do
    [ @target, @source ].each do |merchant|
      create_series(merchant, destination_account: accounts(:credit_card), bill_type: "transfer")
    end

    assert_conflict { merge! @source }
  end

  test "merge! drops an unpaid dismissed bill or suggestion in favour of the bill" do
    pairs = [ "ended", "suggested" ].product([ [ @target, @source ], [ @source, @target ] ])
    bills, dropped = pairs.each_with_index.map do |(status, (merchant, other)), index|
      amount = 50 + index
      [ create_series(merchant, amount: amount), create_series(other, amount: amount, status: status) ]
    end.transpose

    merge! @source

    assert_equal [ @target ], bills.map { |bill| bill.reload.merchant }.uniq
    assert_not RecurringTransaction.exists?(id: dropped.map(&:id))
  end

  test "merge! keeps a dismissed bill or suggestion that was paid" do
    create_series(@target)
    [ "ended", "suggested" ].each do |status|
      bill = create_series(@source)
      pay(bill)
      bill.update_columns(status: status)

      assert_conflict { merge! @source }
      bill.destroy!
    end
  end

  test "merge! keeps a dismissal over a suggestion, and the target's of two alike" do
    dismissed = create_series(@source, status: "ended")
    suggestion = create_series(@target, status: "suggested")
    targets = create_series(@target, amount: 50, status: "ended")
    sources = create_series(@source, amount: 50, status: "ended")

    merge! @source

    assert_equal @target, dismissed.reload.merchant
    assert RecurringTransaction.exists?(targets.id)
    assert_not RecurringTransaction.exists?(id: [ suggestion.id, sources.id ])
  end

  test "merge! moves nothing when a later step fails" do
    bill = create_series(@source)
    dropped = create_series(@target, status: "suggested")
    Rule.stubs(:replace_merchant_references!).raises(ActiveRecord::RecordNotFound)

    assert_raises(ActiveRecord::RecordNotFound) { merge! @source }

    assert_equal @source, bill.reload.merchant
    assert RecurringTransaction.exists?(dropped.id)
  end

  private

    def merge!(*sources)
      Merchant::Merger.new(family: @family, target_merchant: @target, source_merchants: sources).merge!
    end

    def assert_conflict(&block)
      state = -> { [ Merchant.order(:id).ids, Transaction.order(:id).pluck(:id, :merchant_id), RecurringTransaction.order(:id).pluck(:id, :merchant_id) ] }
      error = nil
      assert_no_changes(state) { error = assert_raises(Merchant::Merger::RecurringSeriesConflictError, &block) }
      error
    end

    def create_series(merchant, family: @family, account: accounts(:depository), amount: 42, status: "active", **attributes)
      family.recurring_transactions.create!(
        merchant: merchant, account: account, amount: amount, currency: "USD", status: status, expected_day_of_month: 3,
        last_occurrence_date: Date.current, next_expected_date: 1.month.from_now.to_date, **attributes
      )
    end

    def pay(series)
      occurrence = series.recurring_occurrences.first ||
        series.recurring_occurrences.create!(family: series.family, original_due_on: Date.current, due_on: Date.current, currency: "USD")
      RecurringTransaction::Allocator.new(occurrence).mark_paid!
      occurrence.allocations.confirmed.first!
    end
end
