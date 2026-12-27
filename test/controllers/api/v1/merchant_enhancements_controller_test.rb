# frozen_string_literal: true

require "test_helper"

class Api::V1::MerchantEnhancementsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper, ActiveJob::TestHelper, EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @key = create_api_key(@user)
    use_ai_routes
    @previous_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end

  teardown { Rails.cache = @previous_cache }

  test "counts the bank's merchants without a website" do
    before = fetch_state["enhanceable_count"]
    create_transaction(merchant: ProviderMerchant.create!(name: "Without website", source: "plaid"))
    create_transaction(merchant: ProviderMerchant.create!(name: "With website", source: "plaid", website_url: "shop.example"))

    state = fetch_state

    assert_equal before + 1, state["enhanceable_count"]
    assert_equal [ true, nil, false ], state.values_at("available", "unavailable_reason", "running")
  end

  test "starts once until it is done" do
    assert_enqueued_jobs 1, only: EnhanceProviderMerchantsJob do
      post api_v1_merchant_enhancement_url, headers: api_headers(@key)
      assert_response :accepted
      assert_equal true, fetch_state["running"]

      post api_v1_merchant_enhancement_url, headers: api_headers(@key)
      assert_api_error :conflict, "already_running"
    end
  end

  test "names the reason when AI is not available" do
    use_no_ai
    assert_equal [ false, "not_configured" ], fetch_state.values_at("available", "unavailable_reason")
    assert_refused "ai_unavailable"
    assert_equal "not_configured", response.parsed_body["reason"]

    use_ai_routes
    @family.users.update_all(ai_enabled: false)
    assert_equal [ false, "no_family_consent" ], fetch_state.values_at("available", "unavailable_reason")
    assert_refused "ai_unavailable"
  end

  test "a guest cannot start it" do
    @key = create_api_key(family_guest)

    assert_equal false, fetch_state["available"]
    assert_refused "forbidden"
  end

  test "needs a key, and the write scope to start" do
    get api_v1_merchant_enhancement_url
    assert_response :unauthorized

    @key = create_api_key(@user, "read")
    assert_refused "insufficient_scope"
  end

  private

    def fetch_state
      get api_v1_merchant_enhancement_url, headers: api_headers(@key)
      assert_response :success
      response.parsed_body
    end

    def assert_refused(code)
      assert_no_enqueued_jobs(only: EnhanceProviderMerchantsJob) do
        post api_v1_merchant_enhancement_url, headers: api_headers(@key)
      end
      assert_response :forbidden
      assert_equal code, response.parsed_body["error"]
    end
end
