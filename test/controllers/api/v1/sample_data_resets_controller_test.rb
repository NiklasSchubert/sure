# frozen_string_literal: true

require "test_helper"

class Api::V1::SampleDataResetsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  test "an admin resets the household with sample data" do
    admin = users(:family_admin)

    assert_enqueued_with(job: FamilyResetJob, args: [ admin.family, { load_sample_data_for_email: admin.email } ]) do
      reset create_api_key(admin)
    end

    assert_response :accepted
    assert_equal "queued", response.parsed_body["status"]
  end

  test "is refused to everyone else" do
    assert_no_enqueued_jobs only: FamilyResetJob do
      %i[family_member intro_user].each do |name|
        reset create_api_key(users(name))
        assert_api_error :forbidden, "forbidden"
      end
      reset create_api_key(users(:family_admin), "read")
      assert_api_error :forbidden, "insufficient_scope"

      post "/api/v1/users/reset/sample_data"
      assert_response :unauthorized
    end
  end

  private

    def reset(key)
      post "/api/v1/users/reset/sample_data", headers: { "X-Api-Key" => key.plain_key }
    end
end
