# frozen_string_literal: true

require "test_helper"

class Api::V1::TagReplacementsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @user.api_keys.active.destroy_all
    @headers = api_headers(create_api_key(@user, scopes: [ "read_write" ]))
    @read_only_headers = api_headers(create_api_key(@user, scopes: [ "read" ], source: "mobile"))

    @tag = tags(:one)
    @replacement = tags(:two)
    @foreign = families(:empty).tags.create!(name: "Foreign")
    @carries_both = transactions(:one)
    @carries_tag = transactions(:transfer_out)
    @carries_tag.taggings.create!(tag: @tag)
  end

  test "moves everything to the replacement and deletes the tag" do
    property = properties(:one)
    property.update!(cost_tag_id: @tag.id)

    assert_difference -> { Tag.count } => -1, -> { Tagging.count } => -1 do
      replace @tag, @replacement.id
    end

    assert_response :no_content
    assert_not Tag.exists?(@tag.id)
    assert_equal [ @replacement ], @carries_both.reload.tags.to_a
    assert_equal [ @replacement ], @carries_tag.reload.tags.to_a
    assert_equal @replacement.id, property.reload.cost_tag_id
  end

  test "changes nothing when the replacement is missing, unknown, foreign or the tag itself" do
    [ nil, "", SecureRandom.uuid, "not-a-uuid", @foreign.id, @tag.id, @tag.id.upcase ].each do |replacement_id|
      assert_nothing_changed { replace @tag, replacement_id }
      assert_unprocessable
    end
  end

  test "rolls back the moved tags when destroying fails" do
    Tag.any_instance.stubs(:destroy!).raises(ActiveRecord::RecordNotDestroyed.new("cannot destroy", @tag))

    assert_nothing_changed { replace @tag, @replacement.id }
    assert_unprocessable
  end

  test "changes nothing when the tags change meanwhile" do
    [ ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotUnique, ActiveRecord::Deadlocked ].each do |error|
      Tag.any_instance.stubs(:destroy!).raises(error.new("raised by the database"))

      assert_nothing_changed { replace @tag, @replacement.id }
      assert_unprocessable
      assert_match "Nothing was changed", JSON.parse(response.body)["message"]
    end
  end

  # Clients take a 404 without the not_found code for a server lacking the endpoint.
  test "answers 404 with the not_found code for missing and foreign tags" do
    [ SecureRandom.uuid, "not-a-uuid", @foreign.id ].each do |id|
      assert_nothing_changed { replace id, @replacement.id }
      assert_response :not_found
      assert_equal "not_found", JSON.parse(response.body)["error"]
    end
  end

  test "read-only keys and guests cannot replace" do
    guest_headers = api_headers(create_api_key(family_guest, scopes: [ "read_write" ]))

    { @read_only_headers => "insufficient_scope", guest_headers => "forbidden" }.each do |headers, error|
      assert_nothing_changed { replace @tag, @replacement.id, headers: headers }
      assert_response :forbidden
      assert_equal error, JSON.parse(response.body)["error"]
    end
  end

  test "requires authentication" do
    assert_nothing_changed { replace @tag, @replacement.id, headers: {} }
    assert_response :unauthorized
  end

  private

    def replace(tag, replacement_id, headers: @headers)
      post api_v1_tag_replacement_url(tag), params: { replacement_tag_id: replacement_id }, headers: headers, as: :json
    end

    def assert_unprocessable
      assert_response :unprocessable_entity
      body = JSON.parse(response.body)
      assert_equal "unprocessable_entity", body["error"]
      assert_equal [ body["message"] ], body["errors"]
      assert body["message"].present?
    end

    def assert_nothing_changed(&block)
      state = -> { [ Tag.order(:id).pluck(:id), Tagging.order(:id).pluck(:id, :tag_id, :taggable_id) ] }
      assert_no_changes(state, &block)
    end

    def create_api_key(user, scopes:, source: "web")
      api_key = ApiKey.create!(user: user, name: "Test #{scopes.first} key", scopes: scopes, source: source,
                               display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end
end
