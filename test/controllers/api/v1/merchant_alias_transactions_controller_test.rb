# frozen_string_literal: true

require "test_helper"

class Api::V1::MerchantAliasTransactionsControllerTest < ActionDispatch::IntegrationTest
  include MerchantAliasTestHelper

  setup do
    @user = users(:family_admin)
    @user.api_keys.active.destroy_all
    @headers = headers_for(@user)
    @read_only_headers = headers_for(@user, scopes: [ "read" ], source: "mobile")

    @netflix = merchants(:netflix)
    @bank_netflix = bank_merchant("NETFLIX.COM 8812")
    @existing = import_from_bank("existing", merchant: @bank_netflix)
    @rule = add_rule("contains", "netflix", @netflix)
  end

  test "preview, apply and undo" do
    get api_v1_merchant_alias_existing_transactions_url(@rule), headers: @read_only_headers
    assert_response :success
    preview = response.parsed_body
    assert_equal [ 1, 0 ], preview.values_at("matching_count", "matched_count")
    assert_equal [ @existing.id, "NETFLIX.COM 8812" ], preview["transactions"].sole.values_at("id", "merchant_name")

    post api_v1_merchant_alias_existing_transactions_url(@rule), headers: @headers
    assert_equal({ "changed_count" => 1 }, response.parsed_body)
    assert_equal @netflix, @existing.reload.merchant

    delete api_v1_merchant_alias_existing_transactions_url(@rule), headers: @headers
    assert_equal({ "changed_count" => 1 }, response.parsed_body)
    assert_equal @bank_netflix, @existing.reload.merchant
  end
end
