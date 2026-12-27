# frozen_string_literal: true

require "test_helper"

class Api::V1::TransactionMerchantMatchesControllerTest < ActionDispatch::IntegrationTest
  include MerchantAliasTestHelper

  setup do
    @user = users(:family_admin)
    @user.api_keys.active.destroy_all
    @headers = headers_for(@user)
    @read_only_headers = headers_for(@user, scopes: [ "read" ], source: "mobile")

    @netflix = merchants(:netflix)
    @bank_netflix = bank_merchant("NETFLIX.COM 8812")
    @rule = add_rule("contains", "netflix", @netflix)
  end

  test "a transaction tells why it was matched and can be undone" do
    transaction = import_from_bank("new", merchant: @bank_netflix)

    get api_v1_transaction_merchant_match_url(transaction), headers: @read_only_headers
    assert_response :success
    assert_equal(
      {
        "can_undo" => true,
        "merchant_match" => {
          "match_kind" => "contains", "name" => "netflix", "matched_on" => "merchant_name",
          "original_merchant_name" => "NETFLIX.COM 8812", "via_merchant_name" => nil,
          "origin" => nil, "confidence" => nil
        },
        "merchant_suggestion" => nil
      },
      response.parsed_body
    )

    delete api_v1_transaction_merchant_match_url(transaction), headers: @headers
    assert_response :success
    assert_equal @bank_netflix.id, response.parsed_body.dig("merchant", "id")

    get api_v1_transaction_merchant_match_url(transaction), headers: @headers
    assert_nil response.parsed_body.fetch("merchant_match")
    delete api_v1_transaction_merchant_match_url(transaction), headers: @headers
    assert_response :unprocessable_entity
    assert_equal "no_match", response.parsed_body["error"]
  end

  test "undoing on a transaction needs the right to change its merchant" do
    transaction = import_from_bank("new", merchant: @bank_netflix)
    member = users(:family_member)
    member.api_keys.active.destroy_all
    headers = headers_for(member)
    share = AccountShare.find_or_initialize_by(account: transaction.entry.account, user: member)

    share.update!(permission: "read_only")
    get api_v1_transaction_merchant_match_url(transaction), headers: headers
    assert_equal false, response.parsed_body["can_undo"]
    delete api_v1_transaction_merchant_match_url(transaction), headers: headers
    assert_response :forbidden
    assert_equal @netflix, transaction.reload.merchant

    share.update!(permission: "read_write")
    delete api_v1_transaction_merchant_match_url(transaction), headers: headers
    assert_response :success

    share.destroy!
    get api_v1_transaction_merchant_match_url(transaction), headers: headers
    assert_response :not_found
  end
end
