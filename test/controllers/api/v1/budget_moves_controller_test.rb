# frozen_string_literal: true

require "test_helper"

class Api::V1::BudgetMovesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @member = users(:family_member)
    @family = @user.family
    @user.api_keys.active.destroy_all

    @housing = @family.categories.create!(name: "Move housing", color: "#6172F3")
    @rent = @family.categories.create!(name: "Move rent", parent: @housing)
    @power = @family.categories.create!(name: "Move power", parent: @housing)
    @travel = @family.categories.create!(name: "Move travel", color: "#e99537")

    @budget = budget_with_lines
  end

  test "moves money and answers with the totals and every line that changed" do
    move from: line(@travel), to: line(@rent), amount: "50.25"

    assert_response :success
    assert_equal 149.75, line(@travel).budgeted_spending
    assert_equal 350.25, line(@rent).budgeted_spending
    assert_equal 550.25, line(@housing).budgeted_spending

    body = response.parsed_body
    assert_equal @budget.id, body.dig("budget", "id")
    assert_equal 70_000, body.dig("budget", "allocated_spending_cents")
    assert_equal(
      { @housing.id => 55_025, @rent.id => 35_025, @power.id => 0, @travel.id => 14_975 },
      body["budget_categories"].to_h { |bc| [ bc.dig("category", "id"), bc["budgeted_spending_cents"] ] }
    )
    assert(body["budget_categories"].all? { |bc| bc.key?("available_to_spend_cents") })
  end

  test "moving out of a subcategory lowers its parent" do
    move from: line(@rent), to: line(@travel), amount: "100"

    assert_response :success
    assert_equal [ 200, 400, 300 ], [ @rent, @housing, @travel ].map { |c| line(c).budgeted_spending }
  end

  test "the results equal the web's, carry into the next month included" do
    BudgetCategory.where(budget: @budget).update_all(rollover_enabled: true)
    next_budget = budget_with_lines(start_date: @budget.start_date + 1.month, rollover_enabled: true)
    api_key # outside the transactions that are rolled back

    [ [ @travel, @rent ], [ @rent, @travel ], [ @housing, @travel ], [ @rent, @power ] ].each do |from, to|
      through_api = amounts_after(next_budget) do
        move from: line(from), to: line(to), amount: "120"
        assert_response :success
      end
      through_web = amounts_after(next_budget) do
        sign_in @user
        post move_budget_budget_categories_path(@budget),
             params: { from_id: line(from).id, to_id: line(to).id, budget_category_move: { amount: "120" } },
             as: :turbo_stream
        assert_response :success
      end

      assert_equal through_web, through_api, "#{from.name} to #{to.name}"
      assert through_api.any? { |_, _, carry| carry.positive? }
    end
  end

  test "recomputes the rollover chain after the move has committed" do
    transactions_before = ActiveRecord::Base.connection.open_transactions
    Budget::RolloverCalculator.any_instance.expects(:recompute!).once.with do
      assert_equal transactions_before, ActiveRecord::Base.connection.open_transactions
      assert_equal 100, line(@travel).budgeted_spending
      true
    end

    move from: line(@travel), to: line(@rent), amount: "100"

    assert_response :success
  end

  test "refuses what the budget cannot represent, with the reason" do
    {
      insufficient_funds: [ @travel, @rent, "200.01" ],
      non_positive_amount: [ @travel, @rent, "0" ],
      same_category: [ @travel, @travel, "10" ],
      parent_child: [ @housing, @rent, "10" ]
    }.each do |reason, (from, to, amount)|
      assert_nothing_moved { move from: line(from), to: line(to), amount: amount }

      assert_response :unprocessable_entity
      message = I18n.t("budget_categories.move.errors.#{reason}")
      assert_equal({ "error" => reason.to_s, "message" => message, "errors" => [ message ] }, response.parsed_body)
    end
  end

  test "a parent can only give what its subcategories do not hold" do
    move from: line(@housing), to: line(@travel), amount: "200.01"

    assert_response :unprocessable_entity
    assert_equal "insufficient_funds", response.parsed_body["error"]
  end

  test "refuses a negative amount and one that is not a number" do
    { "-5" => "non_positive_amount", "lots" => "validation_failed", "NaN" => "validation_failed" }.each do |amount, code|
      assert_nothing_moved { move from: line(@travel), to: line(@rent), amount: amount }

      assert_response :unprocessable_entity
      assert_equal code, response.parsed_body["error"]
    end
  end

  test "refuses an amount that would be rounded or is absurdly large" do
    [ "0.00001", "10.12345", "1e-999999999", "1e999999999", "1e16" ].each do |amount|
      assert_nothing_moved { move from: line(@travel), to: line(@rent), amount: amount }

      assert_response :unprocessable_entity, amount
      assert_equal "validation_failed", response.parsed_body["error"]
    end
  end

  test "takes four decimals, trailing zeros aside" do
    move from: line(@travel), to: line(@rent), amount: "10.123400"

    assert_response :success
    assert_equal BigDecimal("189.8766"), line(@travel).budgeted_spending
  end

  test "refuses a request without an amount" do
    assert_nothing_moved do
      post api_v1_budget_moves_url(@budget.id),
           params: { budget_move: { from_id: line(@travel).id, to_id: line(@rent).id } },
           headers: api_headers(api_key)
    end

    assert_response :bad_request
  end

  test "a failure halfway leaves both categories as they were" do
    BudgetCategory.any_instance.stubs(:sync_parent_budgeted_spending!).raises(ActiveRecord::RecordNotFound)

    assert_nothing_moved { move from: line(@travel), to: line(@rent), amount: "50" }

    assert_response :not_found
  end

  test "both categories must belong to the budget" do
    other_month = budget_with_lines(start_date: @budget.start_date - 1.month)

    assert_nothing_moved { move from: line(@travel), to: line(@rent, other_month), amount: "50" }
    assert_response :not_found

    assert_nothing_moved { move from: line(@travel, other_month), to: line(@rent), amount: "50" }
    assert_response :not_found
  end

  test "another family's budget is not found" do
    other_family = families(:empty)
    category = other_family.categories.create!(name: "Other", color: "#123456")
    other_budget = other_family.budgets.create!(period.merge(budgeted_spending: 10, currency: "USD"))
    other_line = other_budget.budget_categories.create!(category: category, budgeted_spending: 10, currency: "USD")

    move from: other_line, to: other_line, amount: "1", budget_id: other_budget.id

    assert_response :not_found
  end

  test "a malformed budget id is not found" do
    move from: line(@travel), to: line(@rent), amount: "1", budget_id: "not-a-uuid"

    assert_response :not_found
  end

  test "moves money in the caller's own personal budget" do
    @family.update!(personal_budgets: true)
    own = budget_with_lines(user: @user)

    move from: line(@travel, own), to: line(@rent, own), amount: "50", budget_id: own.id

    assert_response :success
    assert_equal 150, line(@travel, own).budgeted_spending
    assert_equal 200, line(@travel).budgeted_spending
  end

  test "a member's budget takes a share with write permission" do
    @family.update!(personal_budgets: true)
    theirs = budget_with_lines(user: @member)
    attempt = -> { move from: line(@travel, theirs), to: line(@rent, theirs), amount: "50", budget_id: theirs.id }

    attempt.call
    assert_response :not_found

    share = BudgetShare.create!(owner: @member, viewer: @user, permission: "read_only")
    attempt.call
    assert_response :not_found
    assert_equal 200, line(@travel, theirs).budgeted_spending

    share.update!(permission: "read_write")
    attempt.call
    assert_response :success
    assert_equal 150, line(@travel, theirs).budgeted_spending
  end

  test "a read-only key cannot move money" do
    assert_nothing_moved { move from: line(@travel), to: line(@rent), amount: "50", key: api_key(scope: "read") }

    assert_response :forbidden
  end

  test "requires authentication" do
    post api_v1_budget_moves_url(@budget.id)

    assert_response :unauthorized
  end

  private

    def period(start_date = 3.months.ago.beginning_of_month.to_date)
      { start_date: start_date, end_date: start_date.end_of_month }
    end

    # Housing holds 500: 300 for rent, 200 of its own that power shares.
    def budget_with_lines(user: nil, start_date: period[:start_date], rollover_enabled: false)
      budget = @family.budgets.create!(period(start_date).merge(user: user, budgeted_spending: 3000, currency: "USD"))
      { @housing => 500, @rent => 300, @power => 0, @travel => 200 }.each do |category, amount|
        budget.budget_categories.create!(
          category: category, budgeted_spending: amount, currency: "USD", rollover_enabled: rollover_enabled
        )
      end
      budget
    end

    def line(category, budget = @budget)
      BudgetCategory.find_by!(budget: budget, category: category)
    end

    def move(from:, to:, amount:, budget_id: @budget.id, key: api_key)
      post api_v1_budget_moves_url(budget_id),
           params: { budget_move: { from_id: from.id, to_id: to.id, amount: amount } },
           headers: api_headers(key)
    end

    def amounts_after(next_budget)
      amounts = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        yield
        amounts = BudgetCategory.where(budget: [ @budget, next_budget ], category: [ @housing, @rent, @power, @travel ])
                                .order(:id).pluck(:id, :budgeted_spending, :rolled_over_amount)
        raise ActiveRecord::Rollback
      end
      amounts
    end

    def assert_nothing_moved(&block)
      assert_no_changes(-> { BudgetCategory.order(:id).pluck(:id, :budgeted_spending) }, &block)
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
