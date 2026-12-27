# frozen_string_literal: true

require "test_helper"

class Api::V1::CategorySetsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper, EntriesTestHelper

  setup do
    @member = users(:family_member)
    @family = @member.family
    @key = create_api_key(@member)
  end

  test "adds the default categories once" do
    @family.categories.destroy_all

    2.times do
      post defaults_api_v1_categories_url, headers: api_headers(@key)
      assert_response :no_content
    end

    assert_equal Category.send(:default_categories).map(&:first).sort, @family.categories.reload.pluck(:name).sort
  end

  test "names the default categories in the user's language, whatever the request's is" do
    @family.categories.destroy_all
    @member.update!(locale: "en")

    post defaults_api_v1_categories_url, headers: api_headers(@key).merge("Accept-Language" => "de")

    assert_response :no_content
    assert_includes @family.categories.reload.pluck(:name), I18n.t("models.category.defaults.groceries", locale: :en)
    assert_not_includes @family.categories.pluck(:name), I18n.t("models.category.defaults.groceries", locale: :de)
  end

  test "names the default categories in the language of the request for a user without one" do
    @family.categories.destroy_all
    @member.update_columns(locale: nil)

    post defaults_api_v1_categories_url, headers: api_headers(@key).merge("Accept-Language" => "de")

    assert_includes @family.categories.reload.pluck(:name), I18n.t("models.category.defaults.groceries", locale: :de)
  end

  test "adds nothing while the categories are locked" do
    @family.update!(categories_locked: true)

    assert_no_difference -> { Category.count } do
      post defaults_api_v1_categories_url, headers: api_headers(@key)
    end
    assert_api_error :unprocessable_entity, "categories_locked"
  end

  test "deletes all categories of the family, and its transactions stay" do
    foreign = families(:empty).categories.create!(name: "Foreign", color: "#111111")
    transaction = create_transaction(category: @family.categories.first).transaction

    assert_queries_match(/FROM "families".*FOR UPDATE/) { delete_all count: @family.categories.count }

    assert_response :no_content
    assert_empty @family.categories.reload
    assert_nil transaction.reload.category_id
    assert Category.exists?(foreign.id)
  end

  test "deletes nothing unless the count is right" do
    count = @family.categories.count

    assert_no_difference -> { Category.count } do
      [ count - 1, count + 1, 0 ].each do |wrong|
        delete_all count: wrong
        assert_api_error :conflict, "count_changed"
      end
      [ nil, "", "all", "#{count}x", -1 ].each do |invalid|
        delete_all count: invalid
        assert_api_error :unprocessable_entity, "validation_failed"
      end
      delete all_api_v1_categories_url, headers: api_headers(@key)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "a guest, a read-only key and nobody are refused" do
    guest_key = create_api_key(family_guest)
    read_only_key = create_api_key(users(:family_admin), "read")

    assert_no_difference -> { Category.count } do
      [ [ guest_key, "forbidden" ], [ read_only_key, "insufficient_scope" ] ].each do |key, code|
        delete all_api_v1_categories_url(count: @family.categories.count), headers: api_headers(key)
        assert_api_error :forbidden, code
        post defaults_api_v1_categories_url, headers: api_headers(key)
        assert_api_error :forbidden, code
      end
      delete all_api_v1_categories_url
      assert_response :unauthorized
      post defaults_api_v1_categories_url
      assert_response :unauthorized
    end
  end

  private

    def delete_all(count:)
      delete all_api_v1_categories_url(count: count), headers: api_headers(@key)
    end
end
