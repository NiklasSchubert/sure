require "test_helper"

class RecurringTransaction::BillsOverviewTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @series = recurring_transactions(:netflix_subscription)
    @series.recurring_occurrences.delete_all
    @overview = RecurringTransaction::BillsOverview.new(@family, user: @user)
    travel_to Date.new(2026, 6, 15)
  end

  test "lists open rows up to the horizon and rows closed since the month began" do
    late = occurrence_due(Date.new(2026, 3, 5))
    paid_this_month = occurrence_due(Date.new(2026, 6, 5), status: "paid", closed_at: Time.current)
    occurrence_due(Date.new(2026, 5, 5), status: "paid", closed_at: Time.current)
    occurrence_due(Date.current + RecurringTransaction::BillsOverview::HORIZON_DAYS + 1)

    assert_equal [ late, paid_this_month ].to_set, @overview.occurrences.to_set
  end

  test "leaves income out" do
    @series.update_columns(amount: -100, bill_type: "income")
    occurrence_due(Date.current)

    assert_empty @overview.occurrences
  end

  test "generates occurrences only for a family that has none" do
    RecurringOccurrence.where(family: @family).delete_all

    @overview.materialize_missing_occurrences
    generated = @series.recurring_occurrences.count
    assert_operator generated, :>, 1

    @series.recurring_occurrences.order(:due_on).last.destroy!
    @overview.materialize_missing_occurrences
    assert_equal generated - 1, @series.recurring_occurrences.count
  end

  private
    def occurrence_due(date, **attributes)
      @series.recurring_occurrences.create!(family: @family, original_due_on: date, due_on: date, currency: "USD", **attributes)
    end
end
