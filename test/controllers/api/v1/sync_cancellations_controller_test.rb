# frozen_string_literal: true

require "test_helper"

class Api::V1::SyncCancellationsControllerTest < ActionDispatch::IntegrationTest
  include SettingsApiTestHelper

  setup { @connection = mercury_items(:one) }

  test "cancels a running sync as the web does" do
    sync = @connection.syncs.create!(status: "syncing", syncing_at: Time.current)

    [ @member, @guest ].each do |user|
      cancel(user, sync)
      assert_api_error :not_found, "record_not_found"
    end
    assert_nil sync.reload.cancel_requested_at

    cancel(@admin, sync)
    assert_response :accepted
    assert sync.reload.cancel_requested_at.present?

    finished = @connection.syncs.create!(status: "completed", completed_at: Time.current)
    cancel(@admin, finished)
    assert_api_error :conflict, "already_finished"
  end

  test "needs the write scope" do
    sync = @connection.syncs.create!(status: "syncing", syncing_at: Time.current)
    post "/api/v1/syncs/#{sync.id}/cancel", headers: key_headers(@admin, "read"), as: :json
    assert_nil sync.reload.cancel_requested_at
    assert_response :forbidden
  end

  private

    def cancel(user, sync)
      post "/api/v1/syncs/#{sync.id}/cancel", headers: key_headers(user), as: :json
    end
end
