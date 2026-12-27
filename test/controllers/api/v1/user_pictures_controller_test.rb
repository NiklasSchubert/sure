# frozen_string_literal: true

require "test_helper"

class Api::V1::UserPicturesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @user = users(:family_member)
    @key = create_api_key(@user)
  end

  test "uploads, serves, replaces and removes the picture" do
    upload "profile_image.png", "image/png"
    assert_response :success
    first_id = response.parsed_body["picture_id"]
    assert first_id.present?

    get api_v1_current_user_picture_url, headers: api_headers(@key)
    assert_response :success
    assert_equal "image/webp", response.media_type
    assert_match "no-store", response.headers["Cache-Control"]
    assert_equal "WEBP", response.body.byteslice(8, 4)

    upload "profile_image.png", "image/png"
    assert_not_equal first_id, response.parsed_body["picture_id"]

    delete api_v1_current_user_picture_url, headers: api_headers(@key)
    assert_response :success
    assert_nil response.parsed_body["picture_id"]
    assert_not @user.reload.profile_image.attached?

    get api_v1_current_user_picture_url, headers: api_headers(@key)
    assert_response :not_found
  end

  test "saves no session and counts as no sign-in" do
    @user.update_columns(last_login_at: 3.days.ago)

    assert_no_changes -> { [ Session.count, @user.reload.last_login_at ] } do
      upload "profile_image.png", "image/png"
      assert_response :success
      delete api_v1_current_user_picture_url, headers: api_headers(@key)
      assert_response :success
    end
  end

  test "a file that is no picture leaves the current one alone" do
    upload "profile_image.png", "image/png"
    picture_id = response.parsed_body["picture_id"]

    upload_text_as "text/plain"

    assert_api_error :unprocessable_entity, "validation_failed"
    assert_equal picture_id, User.find(@user.id).profile_image.blob&.id
  end

  test "a picture that cannot be read is missing" do
    upload_text_as "image/png"
    assert_response :success

    get api_v1_current_user_picture_url, headers: api_headers(@key)
    assert_response :not_found
  end

  test "refuses a body without a file" do
    [ {}, { file: "text" } ].each do |params|
      post api_v1_current_user_picture_url, params: params, headers: api_headers(@key)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "needs a key, and the write scope for changes" do
    get api_v1_current_user_picture_url
    assert_response :unauthorized

    @key = create_api_key(@user, "read")
    upload "profile_image.png", "image/png"
    assert_api_error :forbidden, "insufficient_scope"
    delete api_v1_current_user_picture_url, headers: api_headers(@key)
    assert_api_error :forbidden, "insufficient_scope"
  end

  private

    def upload(name, type)
      post api_v1_current_user_picture_url, params: { file: file_fixture_upload(name, type, :binary) }, headers: api_headers(@key)
    end

    def upload_text_as(type)
      file = Rack::Test::UploadedFile.new(StringIO.new("text"), type, original_filename: "picture.png")
      post api_v1_current_user_picture_url, params: { file: file }, headers: api_headers(@key)
    end

    def api_headers(key)
      { "X-Api-Key" => key.plain_key }
    end
end
