# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountActionsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @admin = users(:family_admin)
    @account = accounts(:depository)
    @connected = accounts(:connected)
    @api_key = create_api_key(@admin)
  end

  test "disables and enables, and repeating changes nothing" do
    2.times do
      run_action(:disable)
      assert_response :success
      assert @account.reload.disabled?
    end
    2.times do
      run_action(:enable)
      assert_response :success
      assert @account.reload.active?
    end
  end

  test "sets and removes the user's default account" do
    run_action(:set_default)
    assert_response :success
    assert_equal @account, @admin.reload.default_account
    assert_equal true, JSON.parse(response.body)["is_default"]

    run_action(:remove_default, accounts(:credit_card))
    assert_equal @account, @admin.reload.default_account

    run_action(:remove_default)
    assert_nil @admin.reload.default_account
  end

  test "an account that takes no manual transactions cannot be the default" do
    [ accounts(:investment), @connected ].each do |account|
      run_action(:set_default, account)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "an admin unlinks a connected account" do
    run_action(:unlink, @connected)
    assert_response :success
    assert_not @connected.reload.linked?

    run_action(:unlink, @connected)
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "an unlink that breaks off says so and leaves the account connected" do
    Account.any_instance.stubs(:unlink_provider!).raises(StandardError, "secret details")

    run_action(:unlink, @connected)

    assert_api_error :unprocessable_entity, "validation_failed"
    assert_equal I18n.t("accounts.unlink.error", error: I18n.t("accounts.unlink.generic_error")),
      JSON.parse(response.body)["message"]
    assert @connected.reload.linked?
  end

  test "a member with full control is not offered to unlink" do
    run_action(:unlink, @connected, key: key_for_share(@connected, "full_control"))
    assert_api_error :forbidden, "forbidden"
    assert @connected.reload.linked?
  end

  test "sets one status on every transaction" do
    @admin.family.update!(manual_reconciliation: true)
    transactions = @account.entries.where(entryable_type: "Transaction")
    assert transactions.where.not(reconciled_status: "reconciled").exists?

    run_action(:reconcile_all, params: { reconciled_status: "reconciled" })

    assert_response :success
    assert_equal transactions.count, JSON.parse(response.body)["updated"]
    assert_not transactions.where.not(reconciled_status: "reconciled").exists?
  end

  test "reconciling needs the setting, a manual account and a known status" do
    @admin.family.update!(manual_reconciliation: false)
    run_action(:reconcile_all, params: { reconciled_status: "reconciled" })
    assert_api_error :forbidden, "feature_disabled"

    @admin.family.update!(manual_reconciliation: true)
    run_action(:reconcile_all, params: { reconciled_status: "done" })
    assert_api_error :unprocessable_entity, "validation_failed"
    run_action(:reconcile_all, @connected, params: { reconciled_status: "reconciled" })
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "smaller shares only choose their own default" do
    %w[read_only read_write].each do |permission|
      key = key_for_share(@account, permission)
      %i[disable enable unlink reconcile_all].each do |action|
        run_action(action, key: key)
        assert_api_error :forbidden, "forbidden"
      end
      assert @account.reload.active?

      run_action(:set_default, key: key)
      assert_response :success
      assert_equal @account, users(:family_member).reload.default_account
    end

    run_action(:disable, key: key_for_share(@account, "full_control"))
    assert_response :success
  end

  test "a read-only key and another family change nothing" do
    actions = %i[disable enable set_default remove_default unlink reconcile_all]
    read_key = create_api_key(@admin, "read", source: "mobile")
    foreign_key = create_api_key(users(:empty))
    actions.each do |action|
      run_action(action, key: read_key)
      assert_api_error :forbidden, "insufficient_scope"
      run_action(action, key: foreign_key)
      assert_api_error :not_found, "not_found"
    end
  end

  test "requires authentication" do
    post "/api/v1/accounts/#{@account.id}/disable"
    assert_response :unauthorized
  end

  private

    def run_action(action, account = @account, key: @api_key, params: {})
      post "/api/v1/accounts/#{account.id}/#{action}", params: params, headers: api_headers(key), as: :json
    end
end
