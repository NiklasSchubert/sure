# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountDetailsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @admin = users(:family_admin)
    @account = accounts(:depository)
    @api_key = create_api_key(@admin, "read")
  end

  test "shows what the form edits" do
    @account.update!(notes: "Joint account", institution_name: "Bank")
    @admin.update!(default_account: @account)

    details = get_details
    assert_response :success
    assert_equal "Joint account", details["notes"]
    assert_equal "Bank", details["institution_name"]
    assert_equal @account.balance, details["balance_decimal"].to_d
    assert_equal false, details["linked"]
    assert_equal true, details["is_default"]
    assert_equal "owner", details["permission"]
    assert_nil details["cost_basis_method"]
    assert_nil details["enable_category_matcher"]
  end

  test "shows the details of every type" do
    { loan: "interest_rate", credit_card: "apr", vehicle: "make", property: "address", crypto: "tax_treatment" }.each do |type, field|
      details = get_details(accounts(type))
      assert_response :success
      assert_includes details["type_details"], field
    end
    assert_equal "average", get_details(accounts(:investment))["cost_basis_method"]
  end

  test "the abilities follow the role and the share" do
    @admin.family.update!(manual_reconciliation: true)
    assert_equal %w[delete edit reconcile set_default], granted(get_details)
    assert_equal %w[edit unlink], granted(get_details(accounts(:connected)))

    { "full_control" => %w[edit reconcile set_default], "read_write" => %w[set_default], "read_only" => %w[set_default] }.each do |permission, abilities|
      details = get_details(key: key_for_share(@account, permission))
      assert_equal abilities, granted(details)
      assert_equal permission, details["permission"]
    end

    key = key_for_share(accounts(:connected), "full_control")
    assert_equal %w[edit], granted(get_details(accounts(:connected), key: key))
  end

  test "an uploaded logo is served by the API" do
    @account.logo.attach(io: file_fixture("square-placeholder.png").open, filename: "logo.png", content_type: "image/png")

    logo = get_details["logo"]
    assert_equal true, logo["removable"]
    assert_equal "/api/v1/accounts/#{@account.id}/logo", URI(logo["url"]).path
  end

  test "another family's account is not found" do
    get_details(key: create_api_key(users(:empty)))
    assert_api_error :not_found, "not_found"
  end

  test "requires authentication" do
    get "/api/v1/accounts/#{@account.id}/details"
    assert_response :unauthorized
  end

  private

    def granted(details)
      details["abilities"].select { |_, is_granted| is_granted }.keys.sort
    end

    def get_details(account = @account, key: @api_key)
      get "/api/v1/accounts/#{account.id}/details", headers: api_headers(key)
      JSON.parse(response.body)
    end
end
