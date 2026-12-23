# frozen_string_literal: true

require "test_helper"

class Api::V1::TransferChangesControllerTest < ActionDispatch::IntegrationTest
  include TransferApiTestHelper

  setup do
    set_up_transfer_api
  end

  test "create requires authentication" do
    post api_v1_transfers_url, params: { transfer: create_params }

    assert_response :unauthorized
  end

  test "create is forbidden for a read-only key" do
    assert_no_difference "Transfer.count" do
      post api_v1_transfers_url, params: { transfer: create_params }, headers: headers_for(@user, scope: "read"), as: :json
    end

    assert_response :forbidden
    assert_equal "insufficient_scope", response_json["error"]
  end

  test "create books both sides, with notes" do
    assert_difference "Transfer.count", 1 do
      create_transfer(amount: "25.50", date: "2026-02-01", notes: "Rainy day")
    end

    assert_response :created
    body = response_json
    assert_equal [ "confirmed", "Rainy day" ], body.values_at("status", "notes")
    assert_equal 2, body["transactions"].size
    assert_equal [ body["id"] ], body["transactions"].map { |row| row.dig("transfer", "id") }.uniq

    transfer = Transfer.find(body["id"])
    assert_equal [ @checking, @savings ], [ transfer.from_account, transfer.to_account ]
    assert_equal [ BigDecimal("25.5"), BigDecimal("-25.5") ], amounts_of(transfer)
    assert_equal Date.new(2026, 2, 1), transfer.date
  end

  test "create books fees, tags and a cross-currency rate" do
    create_transfer(to_account_id: euro_account.id, amount: "100", exchange_rate: "0.9", source_fee_amount: "1.5", destination_fee_amount: "0.25", tag_ids: [ tags(:one).id ])

    assert_response :created
    transfer = Transfer.find(response_json["id"])
    assert_equal [ 100, -90 ], amounts_of(transfer)
    assert_equal [ BigDecimal("1.5"), BigDecimal("0.25") ], [ transfer.derived_source_fee_amount, transfer.derived_destination_fee_amount ]
    assert_equal [ [ tags(:one).id ] ] * 2, [ transfer.outflow_transaction.tag_ids, transfer.inflow_transaction.tag_ids ]
  end

  test "create books exactly the received amount, however the rate comes out" do
    {
      "EUR" => [ "3", "2.77" ], "JPY" => [ "17.31", "2689" ], "HUF" => [ "0.07", "25" ], "KWD" => [ "999999999999.99", "307123456789.123" ]
    }.each do |currency, (sent, received)|
      target = create_account(currency, currency: currency)
      request = { to_account_id: target.id, amount: sent, received_amount: received, idempotency_key: SecureRandom.uuid }

      create_transfer(**request)
      assert_response :created
      transfer = Transfer.find(response_json["id"])
      assert_equal [ BigDecimal(sent), -BigDecimal(received) ], amounts_of(transfer), currency

      create_transfer(**request)
      assert_response :ok
      assert_equal transfer.id, response_json["id"]
    end
  end

  test "create looks up the rate when none is given" do
    ExchangeRate.create!(from_currency: "USD", to_currency: "EUR", date: "2026-02-01", rate: "0.8")

    create_transfer(to_account_id: euro_account.id, amount: "10", date: "2026-02-01")

    assert_response :created
    assert_equal [ 10, -8 ], amounts_of(Transfer.find(response_json["id"]))
  end

  test "create without a known rate asks for one" do
    ExchangeRate.stubs(:find_or_fetch_rate).returns(nil)

    assert_create_refused(to_account_id: euro_account.id)
    assert_equal "exchange_rate_unavailable", response_json["error"]
  end

  test "create gives each destination the kind the web gives it" do
    { Loan => "loan_payment", CreditCard => "cc_payment", Investment => "investment_contribution", Depository => "funds_movement" }.each do |type, kind|
      target = create_account(type.name, accountable: type.new)
      create_transfer(to_account_id: target.id)

      assert_response :created
      assert_equal kind, response_json.dig("outflow_transaction", "kind")
    end
  end

  test "create defaults the date to today" do
    create_transfer(date: nil)

    assert_response :created
    assert_equal Date.current.iso8601, response_json.dig("outflow_transaction", "date")
  end

  test "create answers a repeated request with the transfer it already made" do
    key = SecureRandom.uuid
    create_transfer(idempotency_key: key, notes: "First")
    assert_response :created
    first_id = response_json["id"]

    [ key, key.upcase ].each do |repeated|
      assert_no_difference [ "Transfer.count", "Entry.count" ] do
        create_transfer(idempotency_key: repeated, notes: "First")
      end
      assert_response :ok
      assert_equal first_id, response_json["id"]
    end
  end

  test "create without a key books a second transfer" do
    create_transfer

    assert_difference("Transfer.count", 1) { create_transfer }
  end

  test "create answers a key reused for a different request with 409" do
    key = SecureRandom.uuid
    create_transfer(idempotency_key: key, tag_ids: [ tags(:one).id ])

    [ { amount: "99" }, { tag_ids: [ tags(:two).id ] }, { source_fee_amount: "1" }, { to_account_id: create_account("Other").id } ].each do |changed|
      assert_create_refused(status: :conflict, **{ idempotency_key: key, tag_ids: [ tags(:one).id ] }.merge(changed))
      assert_equal "idempotency_key_conflict", response_json["error"]
    end
  end

  test "create books a JSON number exactly as it was written" do
    body = %({"transfer": {"from_account_id": "#{@checking.id}", "to_account_id": "#{@savings.id}", "amount": 10000000000000.0001, "source_fee_amount": 0.0001}})

    post api_v1_transfers_url, params: body, headers: headers_for(@user).merge("Content-Type" => "application/json")

    assert_response :created
    transfer = Transfer.find(response_json["id"])
    assert_equal BigDecimal("10000000000000.0001"), transfer.outflow_transaction.entry.amount
    assert_equal BigDecimal("0.0001"), transfer.derived_source_fee_amount
  end

  test "create refuses amounts, fees and rates it cannot store" do
    {
      amount: [ nil, "", 0, "0", "-5", "abc", "12abc", "1_000", "1,250.50", "0.00001", 0.12345, "1000000000000000", "1e400", "1e-99999999999", "NaN", [ 1 ], false ],
      source_fee_amount: [ "abc", "-1", "1000000000000000", "0.00001", [ 1 ] ],
      destination_fee_amount: [ "abc", "Infinity" ],
      exchange_rate: [ "abc", "0", "-2", "Infinity" ],
      received_amount: [ "abc", "0", "-2", "0.00001" ]
    }.each do |field, values|
      values.each do |value|
        assert_create_refused(to_account_id: euro_account.id, field => value)
        assert_includes response_json["message"], field.to_s
      end
    end
  end

  test "create refuses malformed ids, dates, tags and notes" do
    foreign_tag = families(:empty).tags.create!(name: "Not yours")
    {
      from_account_id: [ nil, "", "nope", [ "x" ] ],
      to_account_id: [ nil, false ],
      idempotency_key: [ "", "not-a-uuid", [ "x" ] ],
      date: [ "2026-13-45", "2026-1-5", "2026-01", 20260120, [ "2026-01-20" ] ],
      tag_ids: [ "x", [ "x" ], [ 5 ], [ SecureRandom.uuid ], [ foreign_tag.id ] ],
      notes: [ 5, [ "x" ], "a\0b" ]
    }.each do |field, values|
      values.each do |value|
        assert_create_refused(field => value)
        assert_includes response_json["message"], field.to_s
      end
    end
  end

  test "create refuses a converted amount outside the stored range" do
    assert_create_refused(to_account_id: euro_account.id, amount: "999999999999999", exchange_rate: "1000")
    assert_create_refused(to_account_id: euro_account.id, amount: "0.0001", exchange_rate: "0.01")
  end

  test "create refuses a rate or received amount within one currency, and both together" do
    assert_create_refused(exchange_rate: "7")
    assert_create_refused(received_amount: "7")
    assert_create_refused(to_account_id: euro_account.id, exchange_rate: "0.9", received_amount: "9")
  end

  test "create refuses the same account on both sides" do
    assert_create_refused(to_account_id: @checking.id)
  end

  test "create answers a missing transfer with 400 and one of the wrong type with 422" do
    { [ {}, { transfer: nil }, { transfer: "" }, { transfer: {} } ] => :bad_request, [ { transfer: "x" }, { transfer: [ 1 ] }, { transfer: [] } ] => :unprocessable_entity }.each do |bodies, status|
      bodies.each do |body|
        post api_v1_transfers_url, params: body, headers: headers_for(@user), as: :json
        assert_response status, body.inspect
      end
    end
  end

  test "create cannot touch another family's account on either side" do
    foreign = create_account("Foreign", owner: users(:empty))

    assert_create_refused(status: :not_found, to_account_id: foreign.id)
    assert_create_refused(status: :not_found, from_account_id: foreign.id)
  end

  test "create cannot use a disabled account or one that is not shared" do
    @savings.update!(status: "disabled")
    assert_create_refused(status: :not_found)
    assert_create_refused(status: :not_found, as_user: @member)
  end

  test "create needs write access to both sides" do
    checking_share = share(@checking, "full_control")
    savings_share = share(@savings, "read_only")
    assert_create_refused(status: :forbidden, as_user: @member)

    checking_share.update!(permission: "read_write")
    savings_share.update!(permission: "full_control")
    assert_create_refused(status: :forbidden, as_user: @member)

    checking_share.update!(permission: "full_control")
    create_transfer(as_user: @member)
    assert_response :created
  end

  test "a creation interrupted after it was saved is found by the next try" do
    Transfer.any_instance.stubs(:sync_account_later).raises(ActiveRecord::Deadlocked).then.returns(nil)
    key = SecureRandom.uuid

    assert_difference "Transfer.count", 1 do
      create_transfer(idempotency_key: key)
      assert_response :service_unavailable
      create_transfer(idempotency_key: key)
      assert_response :ok
    end
  end

  test "a creation that fails halfway leaves nothing behind" do
    Transfer::Creator.any_instance.stubs(:apply_tags!).raises(ActiveRecord::RecordInvalid.new(Transaction.new))

    assert_no_difference [ "Entry.count", "Transaction.count" ] do
      assert_create_refused(tag_ids: [ tags(:one).id ], source_fee_amount: "1")
    end
  end

  test "destroy requires authentication" do
    delete api_v1_transfer_url(book_transfer)

    assert_response :unauthorized
  end

  test "destroy keeps both transactions as ordinary ones and deletes the fees" do
    transfer = book_transfer(source_fee_amount: "1.5")
    legs = [ transfer.outflow_transaction, transfer.inflow_transaction ]
    fee = transfer.fee_transactions.sole
    Sync.where(syncable: [ @checking, @savings ]).delete_all

    remove(transfer)

    assert_response :success
    assert_not Transfer.exists?(transfer.id)
    assert_not Transaction.exists?(fee.id)
    body = response_json
    assert_equal legs.map(&:id).sort, body["transactions"].pluck("id").sort
    assert_equal [ "standard", nil ], body["transactions"].flat_map { |row| row.values_at("kind", "transfer") }.uniq
    assert_equal [ fee.id ], body["removed_transaction_ids"]
    assert_equal [ @checking ], Sync.where(syncable: [ @checking, @savings ]).map(&:syncable)
  end

  test "a transfer can be created again after its removal, even with the same key" do
    key = SecureRandom.uuid
    transfer = book_transfer(idempotency_key: key)
    remove(transfer)

    assert_difference("Transfer.count", 1) { book_transfer(idempotency_key: key) }
  end

  test "destroy a second time answers with not found" do
    transfer = book_transfer
    remove(transfer)
    remove(transfer)

    assert_response :not_found
    assert_equal "record_not_found", response_json["error"]
  end

  test "destroy needs the write scope" do
    transfer = book_transfer

    delete api_v1_transfer_url(transfer), headers: headers_for(@user, scope: "read")

    assert_response :forbidden
    assert Transfer.exists?(transfer.id)
  end

  test "an interrupted removal asks for another try" do
    transfer = book_transfer
    Transfer::Unlinker.any_instance.stubs(:unlink!).raises(ActiveRecord::Deadlocked)

    remove(transfer)

    assert_response :service_unavailable
    assert Transfer.exists?(transfer.id)
  end

  test "destroy leaves another family's transfer alone" do
    stranger = users(:empty)
    foreign = book_transfer(from: create_account("A", owner: stranger), to: create_account("B", owner: stranger))

    remove(foreign)

    assert_response :not_found
    assert Transfer.exists?(foreign.id)
  end

  test "destroy needs write access to one side only, and answers without the hidden one" do
    share(@savings, "full_control")
    transfer = book_transfer

    remove(transfer, as_user: @member)

    assert_response :success
    assert_equal [ transfer.inflow_transaction_id ], response_json["transactions"].pluck("id")
    assert_not Transfer.exists?(transfer.id)
  end

  test "destroy is forbidden with a read-only share or a fee in an account out of reach" do
    share(@savings, "read_only")
    plain = book_transfer
    remove(plain, as_user: @member)
    assert_response :forbidden

    @savings.account_shares.update_all(permission: "full_control")
    with_fee = book_transfer(amount: 50, source_fee_amount: 1)
    remove(with_fee, as_user: @member)
    assert_response :forbidden
    assert_equal 2, Transfer.where(id: [ plain.id, with_fee.id ]).count
  end

  test "a failed removal leaves everything as it was" do
    transfer = book_transfer(source_fee_amount: 1)
    fee = transfer.fee_transactions.sole
    # The transfer row goes last, after its sides and fees have been changed
    Transfer.any_instance.stubs(:destroy_row).raises(ActiveRecord::RecordNotDestroyed.new("no", transfer))

    remove(transfer)

    assert_response :unprocessable_entity
    assert Transaction.exists?(fee.id)
    assert_equal "funds_movement", transfer.outflow_transaction.reload.kind
  end

  private

    def create_params(overrides = {})
      { from_account_id: @checking.id, to_account_id: @savings.id, amount: "10", date: "2026-01-20" }.merge(overrides)
    end

    def create_transfer(as_user: @user, **overrides)
      post api_v1_transfers_url, params: { transfer: create_params(overrides) }, headers: headers_for(as_user), as: :json
    end

    def assert_create_refused(status: :unprocessable_entity, as_user: @user, **overrides)
      assert_no_difference "Transfer.count" do
        create_transfer(as_user: as_user, **overrides)
      end

      assert_response status, "#{overrides.inspect} should answer #{status}"
    end

    def amounts_of(transfer)
      [ transfer.outflow_transaction.entry.amount, transfer.inflow_transaction.entry.amount ]
    end

    def euro_account
      @euro_account ||= create_account("Euro", currency: "EUR")
    end

    def remove(transfer, as_user: @user)
      delete api_v1_transfer_url(transfer), headers: headers_for(as_user)
    end
end
