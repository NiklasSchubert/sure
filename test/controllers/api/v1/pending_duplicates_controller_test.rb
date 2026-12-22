# frozen_string_literal: true

require "test_helper"

class Api::V1::PendingDuplicatesControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper
  include ActiveJob::TestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = accounts(:depository)
    @account.entries.destroy_all

    @hold = create_hold(name: "Restaurant hold", amount: 40, date: 4.days.ago.to_date, external_id: "enable_banking_HOLD")
    @booking = create_transaction(
      account: @account, name: "RESTAURANT GMBH", amount: 46, date: 1.day.ago.to_date,
      external_id: "enable_banking_BOOKED", source: "enable_banking"
    )

    @api_key = create_key(@user, "read_write")
    @read_only_api_key = create_key(@user, "read", source: "mobile")
  end

  # SHOW

  test "shows the suggested booking and the candidates in the web's order" do
    older = create_transaction(account: @account, name: "Older", amount: 7, date: 9.days.ago.to_date)
    create_transaction(account: accounts(:credit_card), name: "Other account", amount: 40)
    create_hold(name: "Another hold", amount: 40)
    suggest(@booking)

    get_duplicate(@hold, key: @read_only_api_key)
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal @booking.entryable_id, body.dig("suggestion", "id")
    assert_equal "RESTAURANT GMBH", body.dig("suggestion", "name")
    assert_equal 1.day.ago.to_date.to_s, body.dig("suggestion", "date")
    assert_equal 4600, body.dig("suggestion", "amount_cents")
    assert_equal [ @booking.entryable_id, older.entryable_id ], body["candidates"].pluck("id")
    assert_equal @hold.transaction.pending_duplicate_candidates.map(&:entryable_id), body["candidates"].pluck("id")
    assert_equal true, body["can_merge"]
    assert_equal true, body["can_dismiss"]
    assert_equal @hold.entryable_id, body.dig("transaction", "id")
    assert_equal 4000, body.dig("transaction", "amount_cents")
    assert_equal false, body["in_transfer"]
  end

  test "pages the candidates" do
    bookings = Array.new(4) { |index| create_transaction(account: @account, date: (2 + index).days.ago.to_date) }

    pages = [ 1, 2, 3 ].map do |page|
      get_duplicate(@hold, params: { page: page, per_page: 2 })
      assert_response :success
      JSON.parse(response.body)
    end

    assert_equal [ @booking, *bookings ].map(&:entryable_id), pages.flat_map { |page| page["candidates"].pluck("id") }
    assert_equal({ "page" => 1, "per_page" => 2, "total_count" => 5, "total_pages" => 3 }, pages.first["pagination"])
  end

  test "loads the candidates without a query for each" do
    get_duplicate(@hold)
    few = count_queries { get_duplicate(@hold) }
    5.times { create_transaction(account: @account) }

    assert_equal few, count_queries { get_duplicate(@hold) }
    assert_equal 6, JSON.parse(response.body)["candidates"].size
  end

  test "scales amounts by the currency's own minor units" do
    { "HUF" => 1500, "JPY" => 1500, "KWD" => 1_500_000 }.each do |currency, cents|
      hold = create_hold(amount: 1500, currency: currency)
      create_transaction(account: @account, amount: 1500, currency: currency)

      get_duplicate(hold)
      assert_equal [ cents ], JSON.parse(response.body)["candidates"].pluck("amount_cents"), currency
    end
  end

  test "shows neither a dismissed suggestion nor one whose booking is gone" do
    suggest(@booking, "dismissed" => true)
    get_duplicate(@hold)
    assert_nil JSON.parse(response.body).fetch("suggestion")

    suggest(@booking)
    @booking.destroy!
    get_duplicate(@hold)
    assert_response :success
    assert_nil JSON.parse(response.body).fetch("suggestion")
  end

  test "a hold the bank booked itself offers nothing to merge, not even its old suggestion" do
    suggest(@booking)
    @hold.transaction.update!(extra: @hold.transaction.extra.except("enable_banking"))
    get_duplicate(@hold)
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal false, body["can_merge"]
    assert_nil body.fetch("suggestion")
    assert_empty body["candidates"]
  end

  # CREATE

  test "merges into the chosen booking with the same outcome as the web" do
    category = categories(:food_and_drink)
    tags = [ tags(:one), tags(:two) ]
    @hold.transaction.update!(category: category, tags: [ tags.first ])
    @hold.update!(notes: "Dinner with Ana")
    @booking.transaction.update!(tags: [ tags.second ])
    @booking.update!(notes: "Invoice 12")

    assert_difference -> { Entry.count } => -1, -> { Transaction.count } => -1 do
      merge(@hold, @booking)
    end
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal @booking.entryable_id, body["id"]
    assert_equal "RESTAURANT GMBH", body["name"]
    assert_equal 4600, body["amount_cents"]
    assert_equal 4.days.ago.to_date.to_s, body["date"]
    assert_equal category.id, body.dig("category", "id")
    assert_equal "Invoice 12\n\nDinner with Ana", body["notes"]
    assert_equal tags.map(&:id).sort, body["tags"].pluck("id").sort
    assert_equal false, body["pending"]
    assert_not Entry.exists?(@hold.id)
  end

  test "a booking the user edited keeps its own date and category" do
    @hold.transaction.update!(category: categories(:food_and_drink))
    @booking.transaction.update!(category: categories(:income))
    @booking.mark_user_modified!

    merge(@hold, @booking)
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal 1.day.ago.to_date.to_s, body["date"]
    assert_equal categories(:income).id, body.dig("category", "id")
  end

  test "recalculates balances from the earlier of both dates" do
    Account.any_instance.expects(:sync_later).with(window_start_date: 4.days.ago.to_date).once

    merge(@hold, @booking)
    assert_response :success
  end

  test "the next bank sync does not bring the merged hold back" do
    connection = connect_enable_banking
    raw_hold = {
      transaction_id: "HOLD", value_date: 4.days.ago.to_date.to_s, credit_debit_indicator: "DBIT",
      transaction_amount: { amount: "40.00", currency: "USD" }, _pending: true
    }
    raw_booking = raw_hold.except(:_pending).merge(
      transaction_id: "BOOKED", booking_date: 1.day.ago.to_date.to_s, status: "BOOK",
      transaction_amount: { amount: "46.00", currency: "USD" }
    )
    connection.update!(raw_transactions_payload: [ raw_hold, raw_booking ])

    merge(@hold, @booking)
    assert_response :success

    assert_no_difference -> { @account.entries.count } do
      result = EnableBankingAccount::Transactions::Processor.new(connection).process
      assert_equal 0, result[:failed]
      assert_equal 1, result[:skipped]
    end
    assert_not @account.entries.exists?(external_id: "enable_banking_HOLD")
  end

  test "merging one side of a transfer deletes the transfer and its fees, but not the other side" do
    other_side = create_transaction(account: accounts(:credit_card), amount: -40, kind: "funds_movement")
    @hold.transaction.update!(kind: "funds_movement")
    transfer = Transfer.create!(
      outflow_transaction: @hold.transaction, inflow_transaction: other_side.transaction, status: "confirmed", amount: 40
    )
    fee = create_transaction(account: @account, name: "Fee", amount: 1)
    transfer.fee_transactions << fee.transaction

    get_duplicate(@hold)
    assert_equal true, JSON.parse(response.body)["in_transfer"]

    merge(@hold, @booking)
    assert_response :success

    assert_nil JSON.parse(response.body)["transfer"]
    assert_not Transfer.exists?(transfer.id)
    assert_not Entry.exists?(fee.id)
    assert_equal "standard", other_side.transaction.reload.kind
    assert_equal "standard", @booking.transaction.reload.kind
  end

  test "a fee of the hold's own transfer is neither suggested, offered nor merged" do
    other_side = create_transaction(account: accounts(:credit_card), amount: -40)
    transfer = Transfer.create!(
      outflow_transaction: @hold.transaction, inflow_transaction: other_side.transaction, status: "confirmed", amount: 40
    )
    fee = create_transaction(account: @account, name: "Fee", amount: 1)
    transfer.fee_transactions << fee.transaction
    suggest(fee)

    get_duplicate(@hold)
    assert_response :success
    body = JSON.parse(response.body)
    assert_nil body.fetch("suggestion")
    assert_equal [ @booking.entryable_id ], body["candidates"].pluck("id")

    [ fee, other_side ].each do |entry|
      assert_no_difference [ "Entry.count", "Transfer.count" ] do
        merge(@hold, entry)
      end
      assert_error :unprocessable_entity, "invalid_posted_transaction"
    end
  end

  test "a split hold cannot be merged into its own part" do
    part, _ = @hold.split!([ { name: "Part", amount: 30, category_id: nil }, { name: "Rest", amount: 10, category_id: nil } ])

    assert_no_difference "Entry.count" do
      merge(@hold, part)
    end
    assert_error :unprocessable_entity, "merge_failed"
    assert_nil @hold.transaction.reload.extra["potential_posted_match"]
  end

  test "a bill the hold paid stays paid, but its payment loses the transaction" do
    bill = create_bill(category: categories(:food_and_drink), amount: 40)
    occurrence = expect_bill(bill, due_on: @hold.date)
    occurrence.update!(status: "paid", closed_at: Time.current, closed_source: "auto")
    payment = occurrence.allocations.create!(entry: @hold, allocated_amount: 40, currency: "USD", source: "auto_matched")

    merge(@hold, @booking)
    assert_response :success

    payment.reload
    assert_nil payment.entry_id
    assert_equal 40, payment.allocated_amount
    assert_equal "paid", occurrence.reload.status
    assert_empty @booking.recurring_allocations
  end

  test "a repeated merge answers that the hold is gone" do
    merge(@hold, @booking)
    assert_response :success

    assert_no_difference "Entry.count" do
      merge(@hold, @booking)
    end
    assert_error :not_found, "not_found"
  end

  test "a hold merged by another request meanwhile is reported as gone" do
    Entry.any_instance.stubs(:lock!).raises(ActiveRecord::RecordNotFound)

    merge(@hold, @booking)
    assert_error :not_found, "not_found"
  end

  test "refuses a transaction that is not pending" do
    other = create_transaction(account: @account, name: "Also booked")

    assert_no_difference "Entry.count" do
      merge(@booking, other)
    end
    assert_error :unprocessable_entity, "not_pending"
  end

  test "refuses a hold the bank booked itself after it was loaded" do
    # The first check of the reloaded row, as if a sync had committed before the lock
    Transaction.any_instance.stubs(:pending?).returns(false)

    assert_no_difference "Entry.count" do
      merge(@hold, @booking)
    end
    assert_error :unprocessable_entity, "not_pending"
  end

  test "refuses anything but a booked transaction of the same account and currency" do
    foreign_account = families(:empty).accounts.create!(
      name: "Foreign", balance: 0, currency: "USD", accountable: Depository.new, owner: users(:empty)
    )
    ineligible = {
      "another account" => create_transaction(account: accounts(:credit_card), amount: 40).entryable_id,
      "another family" => create_transaction(account: foreign_account, amount: 40).entryable_id,
      "another currency" => create_transaction(account: @account, amount: 40, currency: "EUR").entryable_id,
      "another hold" => create_hold(amount: 40).entryable_id,
      "itself" => @hold.entryable_id,
      "an unknown id" => SecureRandom.uuid,
      "no uuid" => "nonsense"
    }

    ineligible.each do |case_name, id|
      assert_no_difference "Entry.count", case_name do
        post_merge(@hold, { pending_duplicate: { posted_transaction_id: id } })
      end
      assert_error :unprocessable_entity, "invalid_posted_transaction"
    end
    assert_nil @hold.transaction.reload.extra["potential_posted_match"]
  end

  test "asks for the booking when none is given" do
    [
      {}, { pending_duplicate: {} }, { pending_duplicate: "text" }, { pending_duplicate: [] },
      { pending_duplicate: [ { posted_transaction_id: @booking.entryable_id } ] },
      { pending_duplicate: { posted_transaction_id: [ "a" ] } }
    ].each do |body|
      post_merge(@hold, body)
      assert_error :unprocessable_entity, "validation_failed"
    end
  end

  test "a refused merge changes nothing, not even the suggestion" do
    suggested = create_transaction(account: @account, name: "Suggested")
    suggest(suggested)
    Transaction.any_instance.stubs(:merge_with_duplicate!).returns(false)

    merge(@hold, @booking)

    assert_error :unprocessable_entity, "merge_failed"
    assert_equal suggested.id, @hold.transaction.reload.extra.dig("potential_posted_match", "entry_id")
  end

  test "a merge that fails halfway changes nothing" do
    @hold.transaction.update!(category: categories(:food_and_drink))
    @hold.update!(notes: "Dinner")
    Entry.any_instance.stubs(:destroy!).raises(ActiveRecord::RecordNotDestroyed.new("refused"))
    Account.any_instance.expects(:sync_later).never

    assert_no_difference "Entry.count" do
      merge(@hold, @booking)
    end

    assert_error :unprocessable_entity, "merge_failed"
    @booking.reload
    assert_equal 1.day.ago.to_date, @booking.date
    assert_nil @booking.notes
    assert_nil @booking.transaction.category_id
    assert_not @booking.user_modified?
    assert_nil @booking.transaction.extra["manual_merge"]
    assert_nil @hold.transaction.reload.extra["potential_posted_match"]
  end

  # DESTROY

  test "dismisses the suggestion for good and keeps both transactions" do
    suggest(@booking)

    2.times do
      assert_no_difference "Entry.count" do
        delete api_v1_transaction_pending_duplicate_url(@hold.transaction), headers: api_headers(@api_key)
      end
      assert_response :success
      assert_equal false, JSON.parse(response.body)["possible_duplicate"]
    end
    assert_equal true, @hold.transaction.reload.extra.dig("potential_posted_match", "dismissed")
  end

  test "has nothing to dismiss without a suggestion" do
    delete api_v1_transaction_pending_duplicate_url(@hold.transaction), headers: api_headers(@api_key)
    assert_error :unprocessable_entity, "no_suggestion"
  end

  test "a dismissal that loses against a merge reports the hold as gone" do
    suggest(@booking)
    Entry.any_instance.stubs(:lock!).raises(ActiveRecord::RecordNotFound)

    delete api_v1_transaction_pending_duplicate_url(@hold.transaction), headers: api_headers(@api_key)
    assert_error :not_found, "not_found"
  end

  test "a dismissal that deadlocks can be told from a missing suggestion" do
    suggest(@booking)
    Entry.any_instance.stubs(:lock!).raises(ActiveRecord::Deadlocked)

    delete api_v1_transaction_pending_duplicate_url(@hold.transaction), headers: api_headers(@api_key)
    assert_error :unprocessable_entity, "dismiss_failed"
    assert @hold.transaction.reload.has_potential_duplicate?
  end

  # ACCESS

  test "a read-only key can look but neither merge nor dismiss" do
    suggest(@booking)

    merge(@hold, @booking, key: @read_only_api_key)
    assert_error :forbidden, "insufficient_scope"
    delete api_v1_transaction_pending_duplicate_url(@hold.transaction), headers: api_headers(@read_only_api_key)
    assert_error :forbidden, "insufficient_scope"

    assert Entry.exists?(@hold.id)
    assert @hold.transaction.reload.has_potential_duplicate?
  end

  test "each share tier may do what it may on the web" do
    member = users(:family_member)
    key = create_key(member, "read_write")
    share = @account.account_shares.find_by!(user: member)
    suggest(@booking)

    {
      "read_only" => { can_merge: false, can_dismiss: false },
      "read_write" => { can_merge: true, can_dismiss: false },
      "full_control" => { can_merge: true, can_dismiss: true }
    }.each do |permission, expected|
      share.update!(permission: permission)

      get_duplicate(@hold, key: key)
      assert_response :success
      assert_equal expected, JSON.parse(response.body, symbolize_names: true).slice(:can_merge, :can_dismiss), permission
    end

    share.update!(permission: "read_write")
    delete api_v1_transaction_pending_duplicate_url(@hold.transaction), headers: api_headers(key)
    assert_error :forbidden, "forbidden"
    assert @hold.transaction.reload.has_potential_duplicate?

    share.update!(permission: "read_only")
    assert_no_difference "Entry.count" do
      merge(@hold, @booking, key: key)
    end
    assert_error :forbidden, "forbidden"

    share.update!(permission: "read_write")
    assert_difference "Entry.count", -1 do
      merge(@hold, @booking, key: key)
    end
    assert_response :success
  end

  test "a booking in an account shared read-only is no target either" do
    member = users(:family_member)
    booking = create_transaction(account: accounts(:credit_card), amount: 40)

    assert_no_difference "Entry.count" do
      merge(@hold, booking, key: create_key(member, "read_write"))
    end
    assert_error :unprocessable_entity, "invalid_posted_transaction"
  end

  test "transactions of another family or an unshared account do not exist" do
    @account.account_shares.destroy_all

    [ users(:empty), users(:family_member) ].each do |user|
      key = create_key(user, "read_write")
      get_duplicate(@hold, key: key)
      assert_error :not_found, "not_found"
      merge(@hold, @booking, key: key)
      assert_error :not_found, "not_found"
      delete api_v1_transaction_pending_duplicate_url(@hold.transaction), headers: api_headers(key)
      assert_error :not_found, "not_found"
    end
    assert Entry.exists?(@hold.id)
  end

  test "requires authentication" do
    get api_v1_transaction_pending_duplicate_url(@hold.transaction)
    assert_response :unauthorized
  end

  private

    def create_key(user, scope, source: "web")
      user.api_keys.active.where(source: source).destroy_all
      ApiKey.create!(
        user: user, name: "Test #{scope}", scopes: [ scope ], source: source,
        display_key: "test_#{SecureRandom.hex(8)}"
      ).tap { |key| Redis.new.del("api_rate_limit:#{key.id}") }
    end

    def create_hold(attributes = {})
      create_transaction(account: @account, source: "enable_banking", **attributes).tap do |entry|
        entry.transaction.update!(extra: { "enable_banking" => { "pending" => true } })
      end
    end

    def suggest(booking, extra = {})
      transaction = @hold.transaction.reload
      transaction.update!(extra: transaction.extra.merge("potential_posted_match" => { "entry_id" => booking.id, **extra }))
    end

    def connect_enable_banking
      item = EnableBankingItem.create!(
        family: @family, name: "Test bank", country_code: "DE", application_id: "app", client_certificate: "cert"
      )
      EnableBankingAccount.create!(
        enable_banking_item: item, name: "Checking", uid: "uid_pending_duplicates", currency: "USD", current_balance: 100
      ).tap { |connection| AccountProvider.create!(account: @account, provider: connection) }
    end

    def get_duplicate(entry, key: @api_key, params: {})
      get api_v1_transaction_pending_duplicate_url(entry.transaction), params: params, headers: api_headers(key)
    end

    def merge(entry, booking, key: @api_key)
      post_merge(entry, { pending_duplicate: { posted_transaction_id: booking.entryable_id } }, key: key)
    end

    # Takes the id from the entry, as the transaction may already be gone
    def post_merge(entry, body, key: @api_key)
      post api_v1_transaction_pending_duplicate_url(entry.entryable_id), params: body, headers: api_headers(key), as: :json
    end

    def assert_error(status, code)
      assert_response status
      body = JSON.parse(response.body)
      assert_equal code, body["error"]
      assert body["message"].present?
    end

    def count_queries
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
      count
    end
end
