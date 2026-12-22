require "test_helper"

class RecurringTransaction::EditorTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @series = recurring_transactions(:netflix_subscription)
    @editor = RecurringTransaction::Editor.new(@series, user: @user)
  end

  test "keeps income negative whatever sign the amount is given with" do
    @series.update!(bill_type: "income", amount: -2000)

    assert @editor.update(amount: "2500")
    assert_equal(-2500, @series.reload.amount)
  end

  test "pins the schedule only when the cadence changes" do
    assert @editor.update(notes: "Shared", frequency_preset: "monthly", frequency_day_of_month: 5)
    assert_not @series.reload.schedule_pinned?

    assert @editor.update(frequency_preset: "monthly", frequency_day_of_month: 6)
    assert @series.reload.schedule_pinned?
  end

  test "saves nothing when one of the fields is refused" do
    assert_not @editor.update(notes: "Shared", account_id: SecureRandom.uuid)

    assert @series.errors.of_kind?(:account, :invalid)
    assert_nil @series.reload.notes
  end

  test "removing keeps a detected series as ended and deletes a manual one" do
    @editor.remove!
    assert @series.reload.ended?

    @series.update!(manual: true)
    @editor.remove!
    assert_not RecurringTransaction.exists?(@series.id)
  end
end
