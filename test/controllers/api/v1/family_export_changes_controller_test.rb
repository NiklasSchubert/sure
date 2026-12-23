# frozen_string_literal: true

require "test_helper"

class Api::V1::FamilyExportChangesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @family = families(:dylan_family)
    @export = @family.family_exports.create!(status: "completed")
    @key = create_api_key(users(:family_admin))
  end

  test "deletes an export with its file" do
    @export.export_file.attach(io: StringIO.new("zip"), filename: "export.zip", content_type: "application/zip")

    assert_enqueued_with(job: ActiveStorage::PurgeJob) do
      assert_difference("FamilyExport.count", -1) { delete_export }
    end

    assert_response :no_content

    delete_export
    assert_api_error :not_found, "record_not_found"
  end

  test "cancels an export whose job was lost" do
    @export.update_columns(status: "processing", updated_at: 61.minutes.ago)

    cancel_export

    assert_response :success
    assert_equal "failed", JSON.parse(response.body).dig("data", "status")
    assert @export.reload.failed?
  end

  test "leaves an export alone that may still finish or has finished" do
    @export.update_columns(status: "processing", updated_at: 59.minutes.ago)
    cancel_export
    assert_api_error :conflict, "not_cancellable"
    assert @export.reload.processing?

    @export.update_columns(status: "completed", updated_at: 2.hours.ago)
    cancel_export
    assert_api_error :conflict, "not_cancellable"
    assert @export.reload.completed?
  end

  test "members and guests are refused" do
    [ users(:family_member), family_guest ].each do |user|
      assert_refused create_api_key(user), :forbidden, "forbidden"
    end
  end

  test "another family's export and a malformed id are not found" do
    outsider = users(:empty)
    outsider.update!(role: "admin")
    assert_refused create_api_key(outsider), :not_found, "record_not_found"

    delete "/api/v1/family_exports/not-a-uuid", headers: api_headers(@key)
    assert_api_error :not_found, "record_not_found"
  end

  test "a read-only key and a missing key are refused" do
    assert_refused create_api_key(users(:family_admin), "read", source: "mobile"), :forbidden, "insufficient_scope"

    delete "/api/v1/family_exports/#{@export.id}"
    assert_response :unauthorized
  end

  private

    def delete_export(key: @key)
      delete "/api/v1/family_exports/#{@export.id}", headers: api_headers(key)
    end

    def cancel_export(key: @key)
      post "/api/v1/family_exports/#{@export.id}/cancel", headers: api_headers(key)
    end

    def assert_refused(key, status, code)
      @export.update_columns(status: "processing", updated_at: 2.hours.ago)

      assert_no_difference("FamilyExport.count") { delete_export(key: key) }
      assert_api_error status, code

      cancel_export(key: key)
      assert_api_error status, code
      assert @export.reload.processing?
    end
end
