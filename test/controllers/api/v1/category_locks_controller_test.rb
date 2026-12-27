# frozen_string_literal: true

require "test_helper"

class Api::V1::CategoryLocksControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @admin = users(:family_admin)
    @family = @admin.family
  end

  test "an admin locks and unlocks the categories" do
    key = create_api_key(@admin)

    [ true, false ].each do |locked|
      patch api_v1_category_lock_url, params: { locked: locked }, headers: api_headers(key), as: :json

      assert_response :success
      assert_equal({ "locked" => locked, "can_change" => true, "can_edit" => true }, response.parsed_body)
      assert_equal locked, @family.reload.categories_locked?
    end
  end

  test "a member and a guest see the lock but cannot change it" do
    @family.update!(categories_locked: true)

    { users(:family_member) => true, family_guest => false }.each do |user, can_edit|
      key = create_api_key(user)
      get api_v1_category_lock_url, headers: api_headers(key)
      assert_response :success
      assert_equal({ "locked" => true, "can_change" => false, "can_edit" => can_edit }, response.parsed_body)

      patch api_v1_category_lock_url, params: { locked: false }, headers: api_headers(key), as: :json
      assert_api_error :forbidden, "forbidden"
    end
    assert @family.reload.categories_locked?
  end

  test "refuses anything but true and false" do
    key = create_api_key(@admin)

    [ nil, "yes", 1 ].each do |locked|
      patch api_v1_category_lock_url, params: { locked: locked }, headers: api_headers(key), as: :json
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "needs a key, and the write scope to change it" do
    get api_v1_category_lock_url
    assert_response :unauthorized

    patch api_v1_category_lock_url, params: { locked: true }, headers: api_headers(create_api_key(@admin, "read")), as: :json
    assert_api_error :forbidden, "insufficient_scope"
    assert_not @family.reload.categories_locked?
  end
end
