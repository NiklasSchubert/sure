# frozen_string_literal: true

require "test_helper"

class Api::V1::BudgetRolloversControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper, SqlQueryCapture

  setup do
    @user = users(:family_admin)
    @member = users(:family_member)
    @family = @user.family
    @user.api_keys.active.destroy_all

    @housing = @family.categories.create!(name: "Rollover housing", color: "#6172F3")
    @rent = @family.categories.create!(name: "Rollover rent", parent: @housing)
    @power = @family.categories.create!(name: "Rollover power", parent: @housing)
    @travel = @family.categories.create!(name: "Rollover travel", color: "#e99537")

    @first, @second, @third = [ 4, 3, 2 ].map { |months| budget_with_lines(months.months.ago) }
    spend(50, @travel, @first)
    spend(80, @rent, @first)
    spend(30, @power, @first)
    spend(500, @travel, @second)
  end

  test "switches rollover on for this and later months and carries what is left" do
    switch line(@travel, @second), true

    assert_response :success
    assert_equal [ false, true, true ], months.map { |budget| line(@travel, budget).rollover_enabled }
    # The month before never opted in, and overspending is not carried
    assert_equal [ 0, 0, 0 ], months.map { |budget| line(@travel, budget)[:rolled_over_amount] }

    switch line(@travel, @first), true

    assert_response :success
    assert_equal [ 0, 150, 0 ], months.map { |budget| line(@travel, budget)[:rolled_over_amount] }
  end

  test "answers with every line whose amounts can have changed" do
    switch line(@rent, @first), true
    switch line(@rent, @second), true

    assert_response :success
    lines = response.parsed_body["budget_categories"].index_by { |bc| bc.dig("category", "id") }
    assert_equal [ @housing, @rent, @power ].map(&:id).to_set, lines.keys.to_set
    assert_equal [ true, 22_000, 52_000 ],
                 lines[@rent.id].values_at("rollover_enabled", "rolled_over_amount_cents", "available_to_spend_cents")
    assert_equal [ false, 22_000, 72_000 ],
                 lines[@housing.id].values_at("rollover_enabled", "rolled_over_amount_cents", "available_to_spend_cents")
  end

  test "the results equal the web's, later months and switching off again included" do
    api_key # outside the transactions that are rolled back

    [ @travel, @housing, @rent, @power ].each do |category|
      [
        [ [ @first, true ] ],
        [ [ @first, true ], [ @second, false ] ],
        [ [ @first, true ], [ @first, false ] ],
        [ [ @second, true ], [ @first, true ], [ @third, false ] ]
      ].each do |choices|
        through_api = state_after do
          choices.each do |budget, enabled|
            switch line(category, budget), enabled
            assert_response :success
          end
        end
        through_web = state_after do
          sign_in @user
          choices.each do |budget, enabled|
            switch_on_the_web line(category, budget), enabled
            assert_response :success
          end
        end

        assert_equal through_web, through_api, "#{category.name}: #{choices.map(&:last)}"
      end
    end
  end

  test "switching off takes the carried money back from later months" do
    switch line(@travel, @first), true
    assert_equal 150, line(@travel, @second)[:rolled_over_amount]

    switch line(@travel, @first), false

    assert_response :success
    assert_equal [ false ] * 3, months.map { |budget| line(@travel, budget).rollover_enabled }
    assert_equal [ 0 ] * 3, months.map { |budget| line(@travel, budget)[:rolled_over_amount] }
  end

  test "leaves the budgeted amounts alone" do
    assert_no_changes -> { BudgetCategory.order(:id).pluck(:id, :budgeted_spending) } do
      switch line(@rent, @first), true
    end

    assert_response :success
  end

  test "repeating a choice changes nothing" do
    2.times { switch line(@travel, @first), true }

    assert_response :success
    assert_equal [ 0, 150, 0 ], months.map { |budget| line(@travel, budget)[:rolled_over_amount] }
  end

  test "recomputes the chain after the choice has committed" do
    transactions_before = ActiveRecord::Base.connection.open_transactions
    Budget::RolloverCalculator.any_instance.expects(:recompute!).once.with do
      assert_equal transactions_before, ActiveRecord::Base.connection.open_transactions
      assert line(@travel, @third).rollover_enabled?
      true
    end

    switch line(@travel, @first), true

    assert_response :success
  end

  test "locks this and later months in their order before changing any" do
    statements = capture_sql_queries { switch line(@travel, @second), true }

    first_write = statements.index { |sql| sql.start_with?('UPDATE "budget_categories"') }
    lock = statements.index { |sql| sql.include?("ORDER BY budgets.start_date FOR UPDATE OF budget_categories") }
    assert_operator lock, :<, first_write
  end

  test "a failed recompute keeps the choice, and repeating it makes up for it" do
    Budget::RolloverCalculator.any_instance.stubs(:recompute!).raises(RuntimeError, "recompute failed")
    assert_raises(RuntimeError) { switch line(@travel, @first), true }

    assert_equal [ [ true, 0 ] ] * 3, months.map { |budget| rollover_of(@travel, budget) }

    Budget::RolloverCalculator.any_instance.unstub(:recompute!)
    switch line(@travel, @first), true

    assert_response :success
    assert_equal [ [ true, 0 ], [ true, 150 ], [ true, 0 ] ], months.map { |budget| rollover_of(@travel, budget) }
  end

  test "a failure halfway leaves every month as it was" do
    BudgetCategory.any_instance.stubs(:propagate_rollover_choice_forward!).raises(ActiveRecord::RecordNotFound)

    assert_nothing_switched { switch line(@travel, @first), true }

    assert_response :not_found
  end

  test "refuses spending without a category" do
    patch api_v1_budget_category_rollover_url(BudgetCategory.uncategorized.id),
          params: { enabled: true }, headers: api_headers(api_key), as: :json

    assert_response :unprocessable_entity
    assert_equal "uncategorized", response.parsed_body["error"]
  end

  test "refuses what is not a boolean" do
    [ "maybe", 1, [ true ], { a: true } ].each do |enabled|
      assert_nothing_switched { switch line(@travel, @first), enabled }

      assert_response :unprocessable_entity, enabled.inspect
      assert_equal "validation_failed", response.parsed_body["error"]
    end
  end

  test "refuses a request without a choice" do
    [ {}, { enabled: nil } ].each do |params|
      patch api_v1_budget_category_rollover_url(line(@travel, @first).id),
            params: params, headers: api_headers(api_key), as: :json

      assert_response :bad_request
    end
  end

  test "another family's category is not found" do
    other_family = families(:empty)
    category = other_family.categories.create!(name: "Other", color: "#123456")
    other_budget = other_family.budgets.create!(period(1.month.ago).merge(budgeted_spending: 10, currency: "USD"))
    other_line = other_budget.budget_categories.create!(category: category, budgeted_spending: 10, currency: "USD")

    assert_nothing_switched { switch other_line, true }

    assert_response :not_found
  end

  test "an unknown or malformed id is not found" do
    [ SecureRandom.uuid, "not-a-uuid" ].each do |id|
      patch api_v1_budget_category_rollover_url(id), params: { enabled: true }, headers: api_headers(api_key), as: :json

      assert_response :not_found
    end
  end

  test "a personal budget and the household's do not affect each other" do
    @family.update!(personal_budgets: true)
    accounts(:depository).update!(owner: @user)
    own = budget_with_lines(4.months.ago, user: @user)
    own_later = budget_with_lines(3.months.ago, user: @user)
    household = -> { [ @first, @second ].map { |budget| rollover_of(@travel, budget) } }
    personal = -> { [ own, own_later ].map { |budget| rollover_of(@travel, budget) } }
    switched_off = [ [ false, 0 ], [ false, 0 ] ]
    switched_on = [ [ true, 0 ], [ true, 150 ] ]

    switch line(@travel, own), true
    assert_response :success
    assert_equal [ switched_on, switched_off ], [ personal.call, household.call ]

    switch line(@travel, own), false
    switch line(@travel, @first), true
    assert_response :success
    assert_equal [ switched_off, switched_on ], [ personal.call, household.call ]
  end

  test "a member's budget takes a share with write permission" do
    @family.update!(personal_budgets: true)
    theirs = budget_with_lines(4.months.ago, user: @member)

    assert_nothing_switched { switch line(@travel, theirs), true }
    assert_response :not_found

    share = BudgetShare.create!(owner: @member, viewer: @user, permission: "read_only")
    assert_nothing_switched { switch line(@travel, theirs), true }
    assert_response :not_found

    share.update!(permission: "read_write")
    switch line(@travel, theirs), true
    assert_response :success
    assert line(@travel, theirs).rollover_enabled?
  end

  test "a read-only key cannot switch rollover" do
    assert_nothing_switched { switch line(@travel, @first), true, key: api_key(scope: "read") }

    assert_response :forbidden
  end

  test "requires authentication" do
    patch api_v1_budget_category_rollover_url(line(@travel, @first).id)

    assert_response :unauthorized
  end

  private

    def months
      [ @first, @second, @third ]
    end

    def period(date)
      { start_date: date.beginning_of_month.to_date, end_date: date.end_of_month.to_date }
    end

    # Housing holds 500: 300 for rent, 200 of its own that power shares.
    def budget_with_lines(date, user: nil)
      budget = @family.budgets.create!(period(date).merge(user: user, budgeted_spending: 3000, currency: "USD"))
      { @housing => 500, @rent => 300, @power => 0, @travel => 200 }.each do |category, amount|
        budget.budget_categories.create!(category: category, budgeted_spending: amount, currency: "USD")
      end
      budget
    end

    def spend(amount, category, budget)
      create_transaction(date: budget.start_date, account: accounts(:depository), amount: amount, category: category)
    end

    def line(category, budget)
      BudgetCategory.find_by!(budget: budget, category: category)
    end

    def rollover_of(category, budget)
      line(category, budget).then { |bc| [ bc.rollover_enabled, bc[:rolled_over_amount] ] }
    end

    def switch(budget_category, enabled, key: api_key)
      patch api_v1_budget_category_rollover_url(budget_category.id),
            params: { enabled: enabled }, headers: api_headers(key), as: :json
    end

    def switch_on_the_web(budget_category, enabled)
      patch budget_budget_category_path(budget_category.budget, budget_category),
            params: {
              budget_category: { budgeted_spending: budget_category.budgeted_spending, rollover_enabled: enabled ? "1" : "0" }
            },
            as: :turbo_stream
    end

    def state_after
      state = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        yield
        state = BudgetCategory.where(budget: months, category: [ @housing, @rent, @power, @travel ])
                              .order(:id).pluck(:id, :budgeted_spending, :rollover_enabled, :rolled_over_amount)
        raise ActiveRecord::Rollback
      end
      state
    end

    def assert_nothing_switched(&block)
      assert_no_changes(-> { BudgetCategory.order(:id).pluck(:id, :rollover_enabled, :rolled_over_amount) }, &block)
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
