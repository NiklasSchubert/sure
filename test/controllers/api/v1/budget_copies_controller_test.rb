# frozen_string_literal: true

require "test_helper"

class Api::V1::BudgetCopiesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @member = users(:family_member)
    @family = @user.family
    @user.api_keys.active.destroy_all
    @family.budgets.destroy_all

    @housing = @family.categories.create!(name: "Copy housing", color: "#6172F3")
    @rent = @family.categories.create!(name: "Copy rent", parent: @housing)

    @this_month = Date.current.beginning_of_month
    @last_month = @this_month - 1.month
    @source = set_up_budget(@last_month)
  end

  test "offers the last budget that was set up for a month without a budget, creating nothing" do
    set_up_budget(@last_month - 1.month)

    assert_no_difference([ "Budget.count", "BudgetCategory.count" ]) { list }

    assert_response :success
    assert_equal [ {
      "owner" => nil,
      "target" => period_json(@this_month).merge("id" => nil),
      "source" => period_json(@last_month).merge("id" => @source.id)
    } ], response.parsed_body["budget_copies"]
    assert_equal false, response.parsed_body["personal_budgets"]
  end

  test "offers nothing for a month that is set up, has nothing before it or is out of range" do
    [ @last_month, @last_month - 1.month, @this_month + 3.years, Date.new(1900, 1, 1) ].each do |month|
      list month: month

      assert_response :success
      assert_empty response.parsed_body["budget_copies"], month
    end
  end

  test "a read-only key can list but not copy" do
    list key: api_key(scope: "read")
    assert_response :success

    assert_no_difference("Budget.count") { copy key: api_key(scope: "read") }
    assert_response :forbidden
  end

  test "copies into a month without a budget" do
    copy

    assert_response :created
    budget = @family.budgets.find_by!(start_date: @this_month)
    assert_equal [ 3000, 5000 ], [ budget.budgeted_spending, budget.expected_income ]
    assert_equal [ 500, 300 ], [ line(budget, @housing), line(budget, @rent) ].map(&:budgeted_spending)
    assert_equal budget.id, response.parsed_body["id"]
    assert_equal true, response.parsed_body["initialized"]
    assert_equal 300_000, response.parsed_body["budgeted_spending_cents"]
  end

  test "copies into a budget that exists but is not set up" do
    budget = Budget.find_or_bootstrap(@family, start_date: @this_month, user: @user)

    assert_no_difference("Budget.count") { copy }

    assert_response :created
    assert_equal 3000, budget.reload.budgeted_spending
  end

  test "the results equal the web's, rollover included" do
    BudgetCategory.where(budget: @source).update_all(rollover_enabled: true)

    through_api = amounts_after do
      copy
      assert_response :created
    end
    through_web = amounts_after do
      sign_in @user
      post copy_previous_budget_path(Budget.date_to_param(@this_month))
      assert_response :redirect
    end

    assert_equal through_web, through_api
    assert through_api.any? { |_, _, _, carry| carry.positive? }
  end

  test "a budget that is set up is left alone" do
    budget = set_up_budget(@this_month, budgeted_spending: 1234)

    copy

    assert_refused "already_initialized"
    assert_equal 1234, budget.reload.budgeted_spending
  end

  test "a budget someone else set up in the meantime is left alone" do
    budget = Budget.find_or_bootstrap(@family, start_date: @this_month, user: @user)
    month_copy = Budget::MonthCopy.new(viewer: @user, owner: nil, date: @this_month)
    assert_not month_copy.target.initialized?
    budget.update!(budgeted_spending: 1234)

    error = assert_raises(Budget::MonthCopy::Refused) { month_copy.copy! }

    assert_equal :already_initialized, error.reason
    assert_equal 1234, budget.reload.budgeted_spending
  end

  test "without an earlier budget it says so and creates none" do
    @source.destroy!

    assert_no_difference("Budget.count") { copy }

    assert_refused "no_source"
  end

  test "a failure halfway leaves the budget not set up" do
    Budget::RolloverCalculator.any_instance.stubs(:recompute!).returns(nil).then.raises(ActiveRecord::RecordNotFound)

    copy

    assert_response :not_found
    budget = @family.budgets.find_by!(start_date: @this_month)
    assert_not budget.initialized?
    assert_equal 0, budget.budget_categories.sum(:budgeted_spending)
  end

  test "respects the date limits" do
    [ @this_month + 25.months, Date.new(1900, 1, 1) ].each do |month|
      assert_no_difference("Budget.count") { copy month: month }

      assert_response :unprocessable_entity
      assert_equal "month_out_of_range", response.parsed_body["error"]
    end
  end

  test "rejects anything but a month" do
    [ "2026-13", "2026-1", "2026-01-01", "jan-2026" ].each do |month|
      get api_v1_budget_copies_url, params: { month: month }, headers: api_headers(api_key)
      assert_response :unprocessable_entity
      assert_equal "validation_failed", response.parsed_body["error"]

      post api_v1_budget_copies_url, params: { budget_copy: { month: month, owner: "household" } }, headers: api_headers(api_key)
      assert_response :unprocessable_entity
    end
  end

  test "month and owner are required" do
    get api_v1_budget_copies_url, headers: api_headers(api_key)
    assert_response :bad_request

    assert_no_difference("Budget.count") do
      post api_v1_budget_copies_url, params: { budget_copy: { month: "2026-01" } }, headers: api_headers(api_key)
    end
    assert_response :bad_request
  end

  test "a month is the period that starts in it when the family's month starts later" do
    @family.update!(month_start_day: 15)
    @family.budgets.destroy_all
    current_start = @family.current_custom_month_period.start_date
    set_up_budget(current_start - 1.month, end_date: current_start - 1.day)

    copy month: current_start

    assert_response :created
    assert_equal current_start.to_s, response.parsed_body["start_date"]
    assert_equal (current_start + 1.month - 1.day).to_s, response.parsed_body["end_date"]
  end

  test "personal and household budgets each copy from their own past" do
    @family.update!(personal_budgets: true)
    set_up_budget(@last_month, user: @user, budgeted_spending: 700)

    list
    assert_equal [ nil, @user.id ], offered_owner_ids
    assert_equal true, response.parsed_body["personal_budgets"]

    copy owner: @user.id
    assert_response :created
    assert_equal 70_000, response.parsed_body["budgeted_spending_cents"]
    assert_equal @user.id, response.parsed_body.dig("owner", "id")

    list
    assert_equal [ nil ], offered_owner_ids

    copy owner: "household"
    assert_response :created
    assert_equal 300_000, response.parsed_body["budgeted_spending_cents"]
    assert_nil response.parsed_body["owner"]
  end

  test "a budget the family does not use is not found" do
    copy owner: @user.id
    assert_response :not_found

    @family.update!(personal_budgets: true, household_budget_enabled: false)
    list
    assert_empty offered_owner_ids
    assert_no_difference("Budget.count") { copy owner: "household" }
    assert_response :not_found
  end

  test "a member's budget takes a share with write permission and must exist" do
    @family.update!(personal_budgets: true, household_budget_enabled: false)
    set_up_budget(@last_month, user: @member, budgeted_spending: 900)
    share = BudgetShare.create!(owner: @member, viewer: @user, permission: "read_write")

    list
    assert_empty offered_owner_ids
    assert_no_difference("Budget.count") { copy owner: @member.id }
    assert_response :not_found

    theirs = Budget.find_or_bootstrap(@family, start_date: @this_month, user: @member)
    share.update!(permission: "read_only")
    list
    assert_empty offered_owner_ids
    copy owner: @member.id
    assert_response :not_found
    assert_not theirs.reload.initialized?

    share.update!(permission: "read_write")
    list
    assert_equal [ @member.id ], offered_owner_ids
    copy owner: @member.id
    assert_response :created
    assert_equal 900, theirs.reload.budgeted_spending
  end

  test "someone from another family is not found" do
    [ users(:empty).id, "not-a-uuid" ].each do |owner|
      copy owner: owner

      assert_response :not_found
    end
  end

  test "requires authentication" do
    get api_v1_budget_copies_url
    assert_response :unauthorized

    post api_v1_budget_copies_url
    assert_response :unauthorized
  end

  private

    def set_up_budget(start_date, user: nil, budgeted_spending: 3000, end_date: start_date.end_of_month)
      budget = @family.budgets.create!(
        start_date: start_date, end_date: end_date, user: user,
        budgeted_spending: budgeted_spending, expected_income: 5000, currency: "USD"
      )
      { @housing => 500, @rent => 300 }.each do |category, amount|
        budget.budget_categories.create!(category: category, budgeted_spending: amount, currency: "USD")
      end
      budget
    end

    def line(budget, category)
      budget.budget_categories.find_by!(category: category)
    end

    def list(month: @this_month, key: api_key)
      get api_v1_budget_copies_url, params: { month: month.strftime("%Y-%m") }, headers: api_headers(key)
    end

    def copy(month: @this_month, owner: "household", key: api_key)
      post api_v1_budget_copies_url,
           params: { budget_copy: { month: month.strftime("%Y-%m"), owner: owner } },
           headers: api_headers(key)
    end

    def offered_owner_ids
      response.parsed_body["budget_copies"].map { |offer| offer.dig("owner", "id") }
    end

    def period_json(month)
      {
        "name" => I18n.l(month, format: :month_year),
        "start_date" => month.to_s,
        "end_date" => month.end_of_month.to_s
      }
    end

    def assert_refused(code)
      assert_response :unprocessable_entity
      message = I18n.t("budgets.copy_previous.#{code}")
      assert_equal({ "error" => code, "message" => message, "errors" => [ message ] }, response.parsed_body)
    end

    def amounts_after
      amounts = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        yield
        budget = @family.budgets.find_by!(start_date: @this_month)
        amounts = budget.budget_categories.order(:category_id)
                        .pluck(:category_id, :budgeted_spending, :rollover_enabled, :rolled_over_amount)
        amounts << [ nil, budget.budgeted_spending, budget.expected_income, 0 ]
        raise ActiveRecord::Rollback
      end
      amounts
    end

    def api_key(scope: "read_write")
      @api_keys ||= {}
      @api_keys[scope] ||= ApiKey.create!(
        user: @user,
        name: "Test #{scope} key",
        scopes: [ scope ],
        source: scope == "read" ? "web" : "mobile",
        display_key: "test_#{scope}_#{SecureRandom.hex(8)}"
      )
    end
end
