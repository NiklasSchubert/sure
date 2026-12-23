# frozen_string_literal: true

require "test_helper"

class Api::V1::TransactionReportingControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper, ActiveJob::TestHelper, EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = accounts(:depository)
    @category = @family.categories.create!(name: "Reporting repairs", color: "#6172F3")
    @entry = create_transaction(account: @account, amount: 120, name: "New boiler", category: @category)
    @key = create_api_key(@user)
  end

  test "excludes a transaction and includes it again" do
    choose @entry, excluded: true

    assert_response :success
    assert_equal [ @entry.entryable_id, true, "standard" ], response.parsed_body.values_at("id", "excluded", "kind")
    assert @entry.reload.excluded?

    choose @entry, excluded: false

    assert_response :success
    assert_equal false, response.parsed_body["excluded"]
    assert_not @entry.reload.excluded?
  end

  test "marks a transaction as one-time and makes it an ordinary one again" do
    choose @entry, one_time: true

    assert_response :success
    assert_equal [ false, "one_time" ], response.parsed_body.values_at("excluded", "kind")
    assert @entry.reload.transaction.one_time?

    choose @entry, one_time: false

    assert_response :success
    assert_equal "standard", response.parsed_body["kind"]
    assert @entry.reload.transaction.standard?
  end

  test "sets both at once" do
    choose @entry, excluded: true, one_time: true

    assert_response :success
    assert_equal [ true, "one_time" ], response.parsed_body.values_at("excluded", "kind")
  end

  test "both leave the budget and the spending, and return to them" do
    before = spending

    %i[excluded one_time].each do |switch|
      choose @entry, switch => true
      assert_equal before.map { |amount| amount - 120 }, spending, switch

      choose @entry, switch => false
      assert_equal before, spending, switch
    end
  end

  test "stored values, budgets and totals equal the web's" do
    subjects = entries_the_web_offers_switches_for
    steps = [
      [ [ :excluded, true ] ],
      [ [ :excluded, true ], [ :excluded, false ] ],
      [ [ :one_time, true ] ],
      [ [ :one_time, true ], [ :one_time, false ] ],
      [ [ :excluded, true ], [ :one_time, true ], [ :excluded, false ] ]
    ]

    subjects.each do |name, (entry, offered)|
      steps.each do |choices|
        next unless choices.all? { |switch, _| offered.include?(switch) }

        through_api = state_after(entry) do
          choices.each do |switch, on|
            choose entry, switch => on
            assert_response :success, "#{name}: #{choices}"
          end
        end
        through_web = state_after(entry) do
          sign_in @user
          choices.each { |switch, on| choose_on_the_web entry, switch, on }
        end

        assert_equal through_web, through_api, "#{name}: #{choices}"
      end
    end
  end

  test "switching off one-time leaves every other kind alone" do
    %w[funds_movement cc_payment loan_payment investment_contribution].each do |kind|
      @entry.transaction.update!(kind: kind)

      choose @entry, one_time: false

      assert_response :success
      assert_equal kind, @entry.transaction.reload.kind
    end
  end

  test "a bank sync cannot undo the choice" do
    tag = @family.tags.create!(name: "Reporting tag")
    @entry.transaction.update!(tags: [ tag ])

    choose @entry, excluded: true, one_time: true

    assert_response :success
    @entry.reload
    assert @entry.user_modified?
    assert @entry.locked?(:excluded)
    assert @entry.transaction.locked?(:kind)
    assert @entry.transaction.locked?(:tag_ids)
    assert_not @entry.locked?(:name)
  end

  test "repeating a choice changes nothing, locks nothing and starts nothing" do
    assert_no_enqueued_jobs only: [ SyncJob, RuleJob ] do
      choose @entry, excluded: false, one_time: false
    end

    assert_response :success
    assert_not @entry.reload.user_modified?
    assert_empty @entry.locked_attributes
    assert_empty @entry.transaction.locked_attributes
  end

  test "a change syncs the account and runs the immediate rules" do
    Entry.any_instance.expects(:sync_account_later).once
    Entry.any_instance.expects(:apply_immediate_rules_later).once.with { |changed_from:| changed_from.present? }

    choose @entry, one_time: true

    assert_response :success
  end

  test "excluding what a sync had excluded keeps a later booking from bringing it back" do
    @entry.transaction.update!(extra: { Entry::AUTO_EXCLUDED_PENDING_KEY => true })
    @entry.update_column(:excluded, true)
    assert @entry.reload.auto_excluded_pending?

    choose @entry, excluded: true

    assert_response :success
    assert_not @entry.reload.auto_excluded_pending?
  end

  test "refuses to include a split transaction, but offers one-time" do
    split_payment(@entry, { amount: 100 }, { amount: 20 })

    [ true, false ].each do |excluded|
      choose @entry, excluded: excluded, one_time: true

      assert_api_error :unprocessable_entity, "split_parent"
      assert_equal [ true, "standard" ], stored(@entry)
    end

    choose @entry, one_time: true
    assert_response :success
    assert_equal [ true, "one_time" ], stored(@entry)
  end

  test "refuses to mark a part of a split as one-time, but excludes it" do
    part, = split_payment(@entry, { amount: 100 }, { amount: 20 })

    [ true, false ].each do |one_time|
      choose part, one_time: one_time, excluded: true

      assert_api_error :unprocessable_entity, "split_child"
      assert_equal [ false, "standard" ], stored(part)
    end

    choose part, excluded: true
    assert_response :success
    assert_equal [ true, "standard" ], stored(part)
  end

  test "refuses what is not a boolean" do
    [ "true", 1, nil, [ true ], { a: true } ].each do |choice|
      %i[excluded one_time].each do |switch|
        choose @entry, switch => choice

        assert_api_error :unprocessable_entity, "validation_failed"
        assert_includes response.parsed_body["message"], switch.to_s
        assert_equal [ false, "standard" ], stored(@entry)
      end
    end
  end

  test "refuses a request without a choice" do
    choose @entry

    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "a failure halfway leaves everything as it was" do
    Entry.any_instance.stubs(:mark_user_modified!).raises(ActiveRecord::RecordInvalid.new(@entry))

    choose @entry, excluded: true, one_time: true

    assert_api_error :unprocessable_entity, "validation_failed"
    assert_equal [ false, "standard" ], stored(@entry)
    assert_empty @entry.reload.locked_attributes
  end

  test "members need full control over the account" do
    %w[read_only read_write].each do |permission|
      @key = key_for_share(@account, permission)

      [ { excluded: true }, { one_time: true } ].each do |choices|
        choose @entry, **choices
        assert_api_error :forbidden, "forbidden"
      end
      assert_equal [ false, "standard" ], stored(@entry)
    end

    @key = key_for_share(@account, "full_control")
    choose @entry, excluded: true, one_time: true

    assert_response :success
    assert_equal [ true, "one_time" ], stored(@entry)
  end

  test "a transaction in an account that is not shared is not found" do
    @key = create_api_key(users(:family_member))
    @account.account_shares.destroy_all

    choose @entry, excluded: true

    assert_api_error :not_found, "not_found"
    assert_equal [ false, "standard" ], stored(@entry)
  end

  test "another family's transaction is not found" do
    other_account = families(:empty).accounts.create!(
      name: "Other", balance: 0, currency: "USD", accountable: Depository.new, owner: users(:empty)
    )
    other_entry = create_transaction(account: other_account)

    choose other_entry, excluded: true, one_time: true

    assert_api_error :not_found, "not_found"
    assert_equal [ false, "standard" ], stored(other_entry)
  end

  test "an unknown or malformed id is not found" do
    [ SecureRandom.uuid, "not-a-uuid" ].each do |id|
      patch api_v1_transaction_reporting_url(id), params: { excluded: true }, headers: api_headers(@key), as: :json

      assert_api_error :not_found, "not_found"
    end
  end

  test "a read-only key cannot change anything" do
    @key = create_api_key(@user, "read", source: "mobile")

    choose @entry, excluded: true

    assert_api_error :forbidden, "insufficient_scope"
    assert_equal [ false, "standard" ], stored(@entry)
  end

  test "requires authentication" do
    patch api_v1_transaction_reporting_url(@entry.entryable_id), params: { excluded: true }, as: :json

    assert_response :unauthorized
  end

  private

    def choose(entry, **choices)
      patch api_v1_transaction_reporting_url(entry.entryable_id),
            params: choices, headers: api_headers(@key), as: :json
    end

    def choose_on_the_web(entry, switch, on)
      fields = if switch == :excluded
        { excluded: on ? "1" : "0" }
      else
        { entryable_attributes: { id: entry.entryable_id, kind: on ? "one_time" : "standard" } }
      end
      patch transaction_path(entry), params: { entry: fields }, as: :turbo_stream
      assert_response :success
    end

    def entries_the_web_offers_switches_for
      both = %i[excluded one_time]
      transfer = create_transfer(from_account: @account, to_account: accounts(:credit_card), amount: 75)
      split = create_transaction(account: @account, amount: 50, category: @category)
      part, = split_payment(split, { amount: 30, category: @category }, { amount: 20 })
      kinds = %w[cc_payment loan_payment investment_contribution].index_with do |kind|
        [ create_transaction(account: @account, amount: 60, kind: kind), both ]
      end

      {
        "expense" => [ @entry, both ],
        "income" => [ create_transaction(account: @account, amount: -80), both ],
        "tagged" => [ create_transaction(account: @account, tags: [ tags(:one) ]), both ],
        "from the bank" => [ create_transaction(account: @account, external_id: "bank", source: "plaid"), both ],
        "investment account" => [ create_transaction(account: accounts(:investment), amount: 15), both ],
        "transfer outflow" => [ transfer.outflow_transaction.entry, both ],
        "transfer inflow" => [ transfer.inflow_transaction.entry, both ],
        "split" => [ split, [ :one_time ] ],
        "part of a split" => [ part, [ :excluded ] ]
      }.merge(kinds)
    end

    def state_after(entry)
      state = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        yield
        stored_entry = Entry.find(entry.id)
        transaction = stored_entry.transaction
        state = {
          entry: stored_entry.attributes.slice("excluded", "user_modified", "amount", "name"),
          entry_locks: stored_entry.locked_attributes.keys.sort,
          transaction: transaction.attributes.slice("kind", "category_id", "extra"),
          transaction_locks: transaction.locked_attributes.keys.sort,
          spending: spending,
          list_totals: Transaction::Search.new(Family.find(@family.id)).totals.to_h
        }
        raise ActiveRecord::Rollback
      end
      state
    end

    # What the income statement, the month's budget and its category add up.
    def spending
      Rails.cache.clear
      family = Family.find(@family.id)
      budget = Budget.find_or_bootstrap(family, start_date: Date.current.beginning_of_month, user: @user)
      [
        IncomeStatement.new(family, user: @user).expense_totals(period: Period.current_month).total,
        budget.actual_spending,
        budget.budget_category_actual_spending(budget.budget_categories.find_by!(category: @category))
      ]
    end

    def stored(entry)
      Entry.find(entry.id).then { |current| [ current.excluded?, current.transaction.kind ] }
    end
end
