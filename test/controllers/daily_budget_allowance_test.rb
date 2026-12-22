require "test_helper"

class DailyBudgetAllowanceTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
    @budget = budgets(:one)
    ensure_tailwind_build
    travel_to @budget.end_date.noon - 1.day
  end

  test "the budget page and the dashboard show what is left per day" do
    allowance = @budget.tap { |budget| budget.current_user = @user }.suggested_daily_spending
    text = I18n.t("budgets.daily_allowance.per_day", amount: allowance[:amount].format, count: 2)

    get budget_path(@budget)
    assert_response :success
    assert_select "p", text: text

    get root_path
    assert_response :success
    assert_select "a[href='#{budget_path(@budget)}'] p", text: text
  end

  test "an overspent budget shows by how much instead" do
    @budget.update!(budgeted_spending: 10)
    create_transaction(account: accounts(:depository), amount: 1_000, name: "Invented purchase", date: @budget.start_date)
    @budget.current_user = @user
    text = I18n.t("budgets.daily_allowance.over_budget", amount: @budget.available_to_spend_money.abs.format)

    get budget_path(@budget)
    assert_select "p.text-destructive", text: text

    get root_path
    assert_select "a[href='#{budget_path(@budget)}'] p.text-destructive", text: text
  end

  test "an overspent budget of a past month shows nothing" do
    past_start = @budget.start_date.prev_month
    past_budget = @family.budgets.create!(start_date: past_start, end_date: past_start.end_of_month,
                                          budgeted_spending: 10, currency: "USD")
    create_transaction(account: accounts(:depository), amount: 1_000, name: "Invented purchase", date: past_start)
    past_budget.current_user = @user
    assert past_budget.available_to_spend.negative?
    text = I18n.t("budgets.daily_allowance.over_budget", amount: past_budget.available_to_spend_money.abs.format)

    get budget_path(past_budget)
    assert_response :success
    assert_select "p", text: text, count: 0
  end

  test "a budget without an amount shows nothing" do
    get root_path
    assert_select "a[href='#{budget_path(@budget)}'] p", count: 1

    @budget.update!(budgeted_spending: nil)
    get root_path
    assert_response :success
    assert_select "a[href='#{budget_path(@budget)}'] p", count: 0
  end

  test "the dashboard creates no budget" do
    @budget.destroy!

    assert_no_difference "Budget.count" do
      get root_path
    end
    assert_response :success
  end

  test "with personal budgets the dashboard shows the user's own" do
    @family.update!(personal_budgets: true)
    get root_path
    assert_select "a[href='#{budget_path(@budget)}'] p", { count: 0 }, "the household budget is not the user's own"

    own_budget = @family.budgets.create!(user: @user, start_date: @budget.start_date, end_date: @budget.end_date,
                                         budgeted_spending: 1_000_000, currency: "USD")
    get root_path
    text = I18n.t("budgets.daily_allowance.per_day", amount: own_budget.suggested_daily_spending[:amount].format, count: 2)
    assert_select "a[href='#{budget_path(own_budget)}'] p", text: text
  end
end
