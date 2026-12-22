require "test_helper"

class EnableBankingEntry::FxPendingMatchTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:depository)
    @adapter = Account::ProviderImportAdapter.new(@account)
    @booked_on = Date.new(2026, 3, 10)
  end

  test "booking claims the hold, which keeps its date" do
    hold = create_hold("LANTERN CAFE/OSLO", 100, date: @booked_on - 3.days)

    booked = nil
    assert_no_difference("@account.entries.count") { booked = import_booking("101.05") }

    assert_equal hold, booked
    assert_equal BigDecimal("101.05"), booked.amount
    assert_equal @booked_on - 3.days, booked.date
    assert_not booked.transaction.pending?
    assert_equal [ hold.external_id ], booked.transaction.extra["auto_claimed_pending_ids"]
  end

  test "a hold the user categorized keeps its category and takes the booked amount" do
    hold = create_hold("LANTERN CAFE/OSLO", 100)
    hold.transaction.update!(category: categories(:food_and_drink))
    hold.transaction.lock_attr!(:category_id)
    hold.mark_user_modified!

    booked = import_booking("101.05", category_id: categories(:income).id)

    assert_equal hold, booked
    booked.reload
    assert_equal categories(:food_and_drink), booked.transaction.category
    assert_equal BigDecimal("101.05"), booked.amount
    assert_not booked.transaction.pending?
  end

  test "an amount the user locked on the hold stays" do
    hold = create_hold("LANTERN CAFE/OSLO", 100)
    hold.lock_attr!(:amount)

    booked = import_booking("101.05")

    assert_equal hold, booked
    assert_equal 100, booked.reload.amount
    assert_not booked.transaction.pending?
  end

  test "accepts a booked amount from 0.5% below to 2% above the hold" do
    hold = create_hold("LANTERN CAFE/OSLO", 100)

    { "99.49" => nil, "99.50" => hold, "102.00" => hold, "102.01" => nil }.each do |amount, expected|
      match = find_match(amount, name: "LANTERN CAFE, OSLO NO")
      expected ? assert_equal(expected, match, amount) : assert_nil(match, amount)
    end
  end

  test "accepts an unrelated name when only one hold fits" do
    hold = create_hold("SQ PAPERBOAT/OSLO", 50)

    assert_equal hold, find_match("50.40", name: "SQ*HARBOUR, OSLO NO")
  end

  test "matches an inflow only with an inflow" do
    refund_hold = create_hold("LANTERN CAFE/OSLO", -100)

    assert_nil find_match("101")
    assert_equal refund_hold, find_match("-101")
  end

  test "prefers an exact amount over a matching name" do
    exact = create_hold("PAPERBOAT/OSLO", 101)
    create_hold("LANTERN CAFE/OSLO", 100)

    assert_equal exact, find_match("101", name: "LANTERN CAFE, OSLO NO")
  end

  test "chooses between several holds by name before amount" do
    named = create_hold("Lantern-Cafe/Oslo", 100)
    create_hold("PAPERBOAT/OSLO", "100.90")

    assert_equal named, find_match("101", name: "LANTERN CAFE, OSLO NO")
  end

  test "chooses the closest amount when the names do not tell" do
    closest = create_hold("PAPERBOAT/OSLO", "100.90")
    create_hold("HARBOUR/OSLO", 100)

    assert_equal closest, find_match("101", name: "LANTERN CAFE, OSLO NO")
    assert_equal closest, find_match("101", name: nil)
  end

  test "claims nothing when several holds fit equally well" do
    create_hold("LANTERN CAFE/OSLO", 100)
    create_hold("LANTERN CAFE/OSLO", 100)

    assert_nil find_match("101", name: "LANTERN CAFE, OSLO NO")
    assert_nil find_match("100", name: "LANTERN CAFE, OSLO NO")
  end

  test "looks back 8 days and never ahead" do
    hold = create_hold("LANTERN CAFE/OSLO", 100, date: @booked_on - 8.days)
    assert_equal hold, find_match("101")

    hold.update!(date: @booked_on - 9.days)
    assert_nil find_match("101")

    hold.update!(date: @booked_on + 1.day)
    assert_nil find_match("101")
  end

  test "ignores holds that are booked, excluded, or in another currency or account" do
    hold = create_hold("LANTERN CAFE/OSLO", 100)
    assert_equal hold, find_match("101")

    { currency: "USD", excluded: true, account: accounts(:credit_card) }.each do |attribute, unfit|
      original = hold.public_send(attribute)
      hold.update!(attribute => unfit)
      assert_nil find_match("101"), attribute
      hold.update!(attribute => original)
    end

    hold.transaction.update!(extra: {})
    assert_nil find_match("101")
  end

  test "other providers still need the exact amount" do
    create_hold("LANTERN CAFE/OSLO", 100, source: "simplefin")

    assert_nil find_match("101", source: "simplefin")
    assert_nil find_match("101")
  end

  private

    def create_hold(name, amount, date: @booked_on - 2.days, source: "enable_banking")
      @account.entries.create!(
        name: name, amount: BigDecimal(amount.to_s), currency: "EUR", date: date,
        source: source, external_id: "#{source}_#{SecureRandom.hex(4)}",
        entryable: Transaction.new(extra: { source => { "pending" => true } })
      )
    end

    def import_booking(amount, **attributes)
      @adapter.import_transaction(
        external_id: "enable_banking_booked", amount: BigDecimal(amount), currency: "EUR",
        date: @booked_on, name: "LANTERN CAFE, OSLO NO", source: "enable_banking", **attributes
      )
    end

    def find_match(amount, name: "LANTERN CAFE, OSLO NO", source: "enable_banking")
      @adapter.find_pending_transaction(date: @booked_on, amount: BigDecimal(amount), currency: "EUR", source: source, name: name)
    end
end
