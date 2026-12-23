# frozen_string_literal: true

require "test_helper"

class Api::V1::TransferDetailsControllerTest < ActionDispatch::IntegrationTest
  include TransferApiTestHelper

  setup do
    set_up_transfer_api
    @transfer = book_transfer(source_fee_amount: "1.5")
  end

  test "show requires authentication" do
    get api_v1_transfer_details_url(@transfer)

    assert_response :unauthorized
  end

  test "shows both sides, the fee and what can be changed" do
    get api_v1_transfer_details_url(@transfer), headers: headers_for(@user, scope: "read")

    assert_response :success
    body = response_json
    assert_equal [ 10_000, "Checking" ], [ body.dig("outflow_transaction", "amount_cents"), body.dig("outflow_transaction", "account", "name") ]
    assert_equal [ -10_000, "Savings" ], [ body.dig("inflow_transaction", "amount_cents"), body.dig("inflow_transaction", "account", "name") ]
    assert_equal [ 150 ], body["fee_transactions"].pluck("amount_cents")
    assert_equal 3, body["transactions"].size
    assert_equal [ false, false, true, true ],
                 body.values_at("category_editable", "investment_contribution_switchable", "can_update", "can_remove")
  end

  test "hides the side in an account the user cannot see" do
    share(@savings, "full_control")

    get api_v1_transfer_details_url(@transfer), headers: headers_for(@member)

    assert_response :success
    body = response_json
    assert_nil body["outflow_transaction"]
    assert_equal "Savings", body.dig("inflow_transaction", "account", "name")
    assert_empty body["fee_transactions"]
    assert_equal 1, body["transactions"].size
    assert_equal [ false, false ], body.values_at("can_update", "can_remove"), "the fee sits in the hidden account"
  end

  test "another family's transfer and an unknown id are not found" do
    stranger = users(:empty)
    foreign = book_transfer(from: create_account("A", owner: stranger), to: create_account("B", owner: stranger))

    [ foreign.id, SecureRandom.uuid, "nope" ].each do |id|
      get api_v1_transfer_details_url(id), headers: headers_for(@user)
      assert_response :not_found
      patch api_v1_transfer_details_url(id), params: { transfer: { notes: "x" } }, headers: headers_for(@user), as: :json
      assert_response :not_found
    end
  end

  test "changes the notes and nothing else" do
    update_details(notes: "Rainy day fund")

    assert_response :success
    assert_equal "Rainy day fund", response_json["notes"]
    assert_equal "Rainy day fund", @transfer.reload.notes
    assert_equal "funds_movement", @transfer.outflow_transaction.kind
  end

  test "changes the category of a loan payment, and clears it" do
    loan = create_account("Loan", accountable: Loan.new)
    @transfer = book_transfer(to: loan)
    category = categories(:food_and_drink)

    update_details(category_id: category.id)
    assert_response :success
    assert_equal({ "id" => category.id, "name" => category.name }, response_json["category"])
    assert @transfer.outflow_transaction.reload.locked?(:category_id)

    update_details(category_id: nil)
    assert_response :success
    assert_nil response_json["category"]
    assert_nil @transfer.outflow_transaction.reload.category_id
  end

  test "refuses a category for a transfer that takes none" do
    update_details(category_id: categories(:food_and_drink).id)

    assert_refused
    assert_nil @transfer.outflow_transaction.reload.category_id
  end

  test "tags both sides" do
    update_details(tag_ids: [ tags(:one).id ])

    assert_response :success
    assert_equal [ tags(:one).id ], response_json["tag_ids"]
    assert_equal [ tags(:one).id ], @transfer.inflow_transaction.reload.tag_ids

    update_details(tag_ids: [])
    assert_empty @transfer.outflow_transaction.reload.tag_ids
  end

  test "switches the investment contribution" do
    @transfer = book_transfer(to: create_account("Broker", accountable: Investment.new))

    update_details(investment_contribution: false)
    assert_response :success
    assert_equal false, response_json["investment_contribution"]
    assert_equal "funds_movement", @transfer.outflow_transaction.reload.kind

    update_details(investment_contribution: true)
    assert_equal "investment_contribution", @transfer.outflow_transaction.reload.kind
  end

  test "refuses values it cannot store" do
    foreign_category = families(:empty).categories.create!(name: "Foreign", color: "#000000", lucide_icon: "circle")
    foreign_tag = families(:empty).tags.create!(name: "Foreign")
    @transfer = book_transfer(to: create_account("Loan", accountable: Loan.new))

    [
      { notes: [ "x" ] }, { notes: 5 }, { notes: "a\0b" },
      { category_id: foreign_category.id }, { category_id: "x" }, { category_id: [ "x" ] },
      { tag_ids: [ foreign_tag.id ] }, { tag_ids: "x" }, { tag_ids: [ 5 ] },
      { investment_contribution: "maybe" }, { investment_contribution: true }
    ].each do |change|
      update_details(**change)
      assert_refused(change.inspect)
    end
  end

  test "answers a request that changes nothing with 400" do
    [ {}, { transfer: {} }, { transfer: "x" }, { transfer: { amount: 5 } } ].each do |body|
      patch api_v1_transfer_details_url(@transfer), params: body, headers: headers_for(@user), as: :json
      assert_response :bad_request, body.inspect
    end
  end

  test "saves all changes or none" do
    @transfer.update!(notes: "Before")
    Transfer::Editor.any_instance.stubs(:update_tags!).raises(ActiveRecord::RecordNotFound)

    update_details(notes: "After", tag_ids: [ tags(:one).id ])

    assert_response :not_found
    assert_equal "Before", @transfer.reload.notes
  end

  test "names what the models refuse" do
    transfer = @transfer.tap { |record| record.errors.add(:base, "Not like this") }
    Transfer::Editor.any_instance.stubs(:update_details!).raises(ActiveRecord::RecordInvalid.new(transfer))

    update_details(notes: "x")

    assert_refused
    assert_equal "Not like this", response_json["message"]
  end

  test "an interrupted change asks for another try" do
    [ ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout ].each do |error|
      Transfer::Editor.any_instance.stubs(:update_details!).raises(error)
      update_details(notes: "x")

      assert_response :service_unavailable
      assert_equal "temporarily_unavailable", response_json["error"]
    end
  end

  test "update needs the write scope" do
    patch api_v1_transfer_details_url(@transfer), params: { transfer: { notes: "x" } },
          headers: headers_for(@user, scope: "read"), as: :json

    assert_response :forbidden
    assert_equal "insufficient_scope", response_json["error"]
  end

  test "update needs write access to both sides, tags only the right to annotate" do
    share(@checking, "full_control")
    savings_share = share(@savings, "read_only")

    update_details(notes: "x", as_user: @member)
    assert_response :forbidden
    update_details(tag_ids: [], as_user: @member)
    assert_response :forbidden

    savings_share.update!(permission: "read_write")
    update_details(tag_ids: [ tags(:one).id ], as_user: @member)
    assert_response :success
    update_details(tag_ids: [], notes: "x", as_user: @member)
    assert_response :forbidden
    assert_nil @transfer.reload.notes
  end

  private

    def update_details(as_user: @user, **changes)
      patch api_v1_transfer_details_url(@transfer), params: { transfer: changes }, headers: headers_for(as_user), as: :json
    end

    def assert_refused(message = nil)
      assert_response :unprocessable_entity, message
      assert_equal "validation_failed", response_json["error"]
    end
end
