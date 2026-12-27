# frozen_string_literal: true

require "test_helper"

class Api::V1::TagSetsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper, EntriesTestHelper

  setup do
    @member = users(:family_member)
    @family = @member.family
  end

  test "deletes all tags of the family, and its transactions stay" do
    foreign = families(:empty).tags.create!(name: "Foreign")
    transaction = create_transaction(tags: [ @family.tags.first ]).transaction

    assert_queries_match(/FROM "families".*FOR UPDATE/) { delete_all count: @family.tags.count }

    assert_response :no_content
    assert_empty @family.tags.reload
    assert_empty transaction.reload.tags
    assert Tag.exists?(foreign.id)
  end

  test "deletes nothing unless the count is right" do
    count = @family.tags.count

    assert_no_difference -> { Tag.count } do
      delete_all count: count + 1
      assert_api_error :conflict, "count_changed"
      delete_all count: nil
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "the list says who may change the tags" do
    { @member => true, family_guest => false }.each do |user, can_edit|
      get api_v1_tags_url, headers: api_headers(create_api_key(user))
      assert_equal [ can_edit ], response.parsed_body.pluck("can_edit").uniq
    end
  end

  test "a guest, a read-only key and nobody are refused" do
    assert_no_difference -> { Tag.count } do
      delete all_api_v1_tags_url, headers: api_headers(create_api_key(family_guest))
      assert_api_error :forbidden, "forbidden"

      delete all_api_v1_tags_url, headers: api_headers(create_api_key(@member, "read"))
      assert_api_error :forbidden, "insufficient_scope"

      delete all_api_v1_tags_url
      assert_response :unauthorized
    end
  end

  private

    def delete_all(count:)
      delete all_api_v1_tags_url(count: count), headers: api_headers(create_api_key(@member))
    end
end
