# frozen_string_literal: true

require "test_helper"

class Api::V1::SyncPresencesControllerTest < ActionDispatch::IntegrationTest
  PUBLIC_IP = "81.2.3.4"
  USER_AGENT = "ExampleClient/1.0"

  setup do
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)

    @user = users(:family_admin)
    @family = @user.family
    @family.enable_banking_items.destroy_all
    @item = create_item(@family)

    @user.api_keys.active.destroy_all
    @api_key = create_api_key(@user, scopes: [ "read_write" ])
    @read_only_api_key = create_api_key(@user, scopes: [ "read" ], source: "mobile")
  end

  test "starts a family sync and remembers who is present" do
    freeze_time do
      assert_enqueued_with(job: SyncJob) { report_presence }
      assert_response :accepted
      assert_equal(
        { "status" => "started", "sync_id" => @family.syncs.ordered.first.id, "retry_after_seconds" => 1800 },
        response.parsed_body
      )
    end

    assert_equal({ "Psu-Ip-Address" => PUBLIC_IP, "Psu-User-Agent" => USER_AGENT }, @item.build_psu_headers)
  end

  test "starts no second sync within 30 minutes" do
    freeze_time
    report_presence
    assert_response :accepted

    travel 30.minutes - 1.second
    assert_no_difference(-> { @family.syncs.count }) { report_presence }
    assert_response :success
    assert_equal({ "status" => "fresh", "last_sync_age_seconds" => 1799, "retry_after_seconds" => 1 }, response.parsed_body)

    travel 1.second
    assert_difference(-> { @family.syncs.count }) { report_presence }
    assert_response :accepted
  end

  test "force shortens the interval to 2 minutes" do
    freeze_time
    report_presence
    assert_response :accepted

    travel 2.minutes - 1.second
    report_presence(params: { force: true })
    assert_response :success
    assert_equal({ "status" => "fresh", "last_sync_age_seconds" => 119, "retry_after_seconds" => 1681 }, response.parsed_body)

    travel 1.second
    report_presence(params: { force: false })
    assert_equal "fresh", response.parsed_body["status"]

    report_presence(params: { force: true })
    assert_response :accepted
    assert_equal "started", response.parsed_body["status"]
  end

  test "families are limited separately" do
    report_presence
    assert_response :accepted

    other_user = users(:empty)
    create_item(other_user.family)
    report_presence(api_key: create_api_key(other_user, scopes: [ "read_write" ]))
    assert_response :accepted
  end

  test "syncs nothing for a client without a public address" do
    assert_unavailable("no_public_ip") { report_presence(ip: "192.168.1.20") }
  end

  test "syncs nothing without an Enable Banking connection, whatever other families have" do
    @item.update!(family: families(:empty))

    assert_unavailable("no_enable_banking_connection") { report_presence }
  end

  test "syncs nothing when one bank requires a header the client cannot supply" do
    create_item(@family, aspsp_required_psu_headers: [ "Psu-Ip-Address", "Psu-Geo-Location" ])

    assert_unavailable("psu_headers_unsatisfiable") { report_presence }
  end

  test "syncs nothing when a required user agent is missing" do
    @item.update!(aspsp_required_psu_headers: [ "psu-user-agent" ])

    assert_unavailable("psu_headers_unsatisfiable") { report_presence(user_agent: "") }
  end

  test "a read-only key cannot start a sync" do
    assert_no_enqueued_jobs(only: SyncJob) { report_presence(api_key: @read_only_api_key) }
    assert_response :forbidden
    assert_equal "insufficient_scope", response.parsed_body["error"]
  end

  test "requires authentication" do
    post api_v1_sync_presence_url
    assert_response :unauthorized
  end

  private

    def report_presence(api_key: @api_key, ip: PUBLIC_IP, user_agent: USER_AGENT, params: {})
      post api_v1_sync_presence_url, params: params, as: :json,
           headers: { "X-Api-Key" => api_key.display_key, "REMOTE_ADDR" => ip, "User-Agent" => user_agent }
    end

    def assert_unavailable(reason, &request)
      assert_no_enqueued_jobs(only: SyncJob, &request)
      assert_response :success
      assert_equal({ "status" => "unavailable", "reason" => reason }, response.parsed_body)
      assert_nil EnableBankingItem::PsuPresence.find(@family.id)
    end

    def create_item(family, **attributes)
      EnableBankingItem.create!(family: family, name: "Example Bank", country_code: "DE",
                                application_id: "app", client_certificate: "cert", **attributes)
    end

    def create_api_key(user, scopes:, source: "web")
      api_key = ApiKey.create!(user: user, name: "Test #{scopes.first} key", scopes: scopes, source: source,
                               display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end
end
