# frozen_string_literal: true

require "test_helper"

class Api::V1::ProviderConnectionSchedulesControllerTest < ActionDispatch::IntegrationTest
  include SettingsApiTestHelper

  setup { @connection = mercury_items(:one) }

  test "sets, changes and clears the schedule" do
    schedule(@admin, 60)
    assert_response :success
    assert_equal 60, response.parsed_body["sync_interval_minutes"]
    assert response.parsed_body["next_sync_at"].present?

    schedule(@admin, 15)
    assert_equal 15, @connection.reload.sync_schedule.interval_minutes

    schedule(@admin, nil)
    assert_response :success
    assert_equal({ "sync_interval_minutes" => nil, "next_sync_at" => nil }, response.parsed_body)
    assert_nil @connection.reload.sync_schedule
  end

  test "refuses other intervals and other people" do
    [ 7, "60", "", true ].each do |interval|
      schedule(@admin, interval)
      assert_api_error :unprocessable_entity, "validation_failed"
    end

    patch schedule_path(@connection), headers: key_headers(@admin), as: :json
    assert_api_error :unprocessable_entity, "validation_failed"

    [ @member, @guest ].each do |user|
      schedule(user, 60)
      assert_api_error :forbidden, "forbidden"
    end
    assert_nil @connection.reload.sync_schedule
  end

  test "needs the write scope" do
    patch schedule_path(@connection), params: { interval_minutes: 60 }, headers: key_headers(@admin, "read"), as: :json
    assert_nil @connection.reload.sync_schedule
    assert_response :forbidden
  end

  private

    def schedule_path(connection)
      "/api/v1/provider_connections/#{connection.id}/sync_schedule?provider_type=#{connection.class.name}"
    end

    def schedule(user, interval_minutes)
      patch schedule_path(@connection), params: { interval_minutes: interval_minutes }, headers: key_headers(user), as: :json
    end
end
