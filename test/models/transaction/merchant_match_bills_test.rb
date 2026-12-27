require "test_helper"

# Rules never move bills, so bills know payments by the merchant the bank reported.
class Transaction::MerchantMatchBillsTest < ActiveSupport::TestCase
  include EntriesTestHelper, MerchantAliasTestHelper

  setup do
    @family = families(:dylan_family)
    @family.recurring_transactions.destroy_all
    @bank_netflix = bank_merchant("NETFLIX.COM 8812")
    @bill = create_bill(@bank_netflix)
  end

  test "saving, applying and undoing a rule leaves bills alone" do
    import_from_bank("old", merchant: @bank_netflix, amount: 15)
    twin = create_bill(merchants(:netflix))
    state = -> { @family.recurring_transactions.order(:id).map(&:attributes) }

    assert_no_changes state do
      rule = @family.merchant_aliases.new(match_kind: "contains", name: "netflix", merchant: merchants(:netflix), origin: "user")
      assert rule.save_if_free
      existing = rule.existing_transactions(users(:family_admin))
      assert_equal 1, existing.apply!
      assert_equal 1, existing.undo!
    end
    assert RecurringTransaction.exists?(twin.id)
  end

  test "a matched payment settles, covers and is offered for the bill of the reported merchant" do
    add_rule("contains", "netflix", merchants(:netflix))
    payment = import_from_bank("new", merchant: @bank_netflix, amount: 15)
    assert_equal merchants(:netflix), payment.merchant
    occurrence = @bill.recurring_occurrences.order(:due_on).first

    assert_equal @bill, @family.recurring_transactions.covering(payment.entry)
    offered = RecurringTransaction::PaymentCandidates.new(occurrence, user: users(:family_admin)).ranked
    assert_equal [ payment.entry ], offered.map(&:first)
    assert_equal [ payment.entry ], @bill.matching_transactions.to_a

    RecurringTransaction::Matcher.new(@family).run!
    assert_equal [ payment.entry.id ], occurrence.allocations.pluck(:entry_id)
  end

  test "so does one that a merge and a rule led on from the bill's merchant" do
    @bill.destroy!
    merge_merchants(@bank_netflix, into: merchants(:netflix))
    bill = create_bill(merchants(:netflix))
    add_rule("exact", merchants(:netflix).name, merchants(:amazon))
    payment = import_from_bank("new", merchant: @bank_netflix, amount: 15)

    assert_equal merchants(:amazon), payment.merchant
    assert_equal bill, @family.recurring_transactions.covering(payment.entry)
  end

  test "an undone or changed match does not count" do
    add_rule("contains", "netflix", merchants(:netflix))
    payment = import_from_bank("new", merchant: @bank_netflix, amount: 15)
    payment.update!(merchant: merchants(:amazon))

    assert_nil @family.recurring_transactions.covering(payment.reload.entry)
  end

  test "detection neither suggests the bill again nor stops refreshing it" do
    add_rule("contains", "netflix", merchants(:netflix))
    dates = [ 2, 1, 0 ].map { |months| Date.current - months.months }
    dates.each { |date| import_from_bank("paid #{date}", merchant: @bank_netflix, amount: 15, date: date) }

    assert_empty RecurringTransaction::Identifier.new(@family).candidate_patterns
    assert_no_difference "RecurringTransaction.count" do
      RecurringTransaction::Identifier.new(@family).identify_recurring_patterns
    end
    assert_equal [ 3, dates.last ], [ @bill.reload.occurrence_count, @bill.last_occurrence_date ]
  end

  [ true, false ].product([ true, false ]).each do |reported_first, at_once|
    order = "#{reported_first ? "its" : "the other"} payment first, #{at_once ? "at once" : "one by one"}"
    test "of equal bills the one of the reported merchant gets the payment, #{order}" do
      twin = create_bill(merchants(:netflix))
      add_rule("contains", "netflix", merchants(:netflix))
      bills = [ [ @bill, @bank_netflix ], [ twin, merchants(:netflix) ] ]
      bills.reverse! unless reported_first

      payments = bills.to_h do |bill, merchant|
        payment = import_from_bank("paid #{bill.id}", merchant: merchant, amount: 15)
        assert_equal merchants(:netflix), payment.merchant
        assert_equal bill, @family.recurring_transactions.covering(payment.entry)
        RecurringTransaction::Matcher.new(@family).run! unless at_once
        [ bill, payment.entry ]
      end
      RecurringTransaction::Matcher.new(@family).run! if at_once

      payments.each do |bill, entry|
        allocation = RecurringAllocation.where(entry: entry).sole
        assert_equal [ bill, "confirmed" ], [ allocation.recurring_occurrence.recurring_transaction, allocation.state ]
        assert_equal [ entry ], bill.matching_transactions.to_a
      end
    end
  end

  test "a bill of the current merchant that fits better still gets the payment" do
    @bill.destroy!
    create_bill(@bank_netflix, amount: 29)
    fitting = create_bill(merchants(:netflix))
    add_rule("contains", "netflix", merchants(:netflix))
    payment = import_from_bank("new", merchant: @bank_netflix, amount: 15)
    assert_equal merchants(:netflix), payment.merchant

    RecurringTransaction::Matcher.new(@family).run!
    allocation = RecurringAllocation.where(entry: payment.entry).sole
    assert_equal fitting, allocation.recurring_occurrence.recurring_transaction
    assert_equal [ payment.entry ], fitting.matching_transactions.to_a
    assert_equal fitting, @family.recurring_transactions.covering(payment.entry)
  end

  test "detection refreshes each of two equal bills from its own payments" do
    twin = create_bill(merchants(:netflix))
    @family.recurring_transactions.update_all(manual: false)
    add_rule("contains", "netflix", merchants(:netflix))
    dates = [ 2, 1, 0 ].map { |months| Date.current - months.months }
    dates.each do |date|
      import_from_bank("bank #{date}", merchant: @bank_netflix, amount: 15, date: date)
      import_from_bank("own #{date}", merchant: merchants(:netflix), amount: 15, date: date)
    end

    assert_no_difference("RecurringTransaction.count") { RecurringTransaction::Identifier.new(@family).identify_recurring_patterns }
    assert_equal [ 3, 3 ], [ @bill, twin ].map { |bill| bill.reload.occurrence_count }
  end

  test "matching looks the reported merchants up at once, not per payment" do
    add_rule("contains", "netflix", merchants(:netflix))
    count = -> do
      queries = capture_sql_queries { RecurringTransaction::Matcher.new(@family).run! }
      queries.count { |sql| sql.include?('FROM "data_enrichments"') }
    end
    import_from_bank("one", merchant: bank_merchant("Netflix 1"), amount: 700)
    single = count.call
    3.times { |index| import_from_bank("more #{index}", merchant: bank_merchant("Netflix 1"), amount: 800 + index * 50) }

    assert_equal single, count.call
  end

  private
    def create_bill(merchant, amount: 15)
      @family.recurring_transactions.create!(
        account: accounts(:depository), merchant: merchant, amount: amount, currency: "USD", bill_type: "bill",
        expected_day_of_month: Date.current.day, anchor_date: Date.current, last_occurrence_date: Date.current,
        next_expected_date: Date.current, status: "active", manual: true
      )
    end
end
