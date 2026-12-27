# frozen_string_literal: true

require "test_helper"

class Api::V1::CurrentUsersControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @user = users(:family_admin)
    @key = create_api_key(@user)
  end

  test "shows the profile, the preferences and what may be changed" do
    get api_v1_current_user_url, headers: api_headers(@key)

    assert_response :success
    body = response.parsed_body
    assert_equal [ @user.id, "bob@bobdylan.com", "Bob", "Dylan", "admin" ], body.values_at("id", "email", "first_name", "last_name", "role")
    assert_equal [ true, false, false, false ],
      body.values_at("show_split_grouped", "show_balance_updates", "rule_prompts_disabled", "preview_features_enabled")
    assert_equal [ nil, nil ], body.values_at("unconfirmed_email", "picture_id")
    assert_includes body["changeable_fields"], "ai_enabled"
    assert_empty body.keys.grep(/password|otp|token|webauthn/)
  end

  test "every role changes its own profile and preferences only" do
    { family_admin: "admin", family_member: "member", intro_user: "guest" }.each do |name, role|
      user = users(name)
      update({ first_name: " Ada ", last_name: "", locale: "de", default_account_order: "balance_desc", rule_prompts_disabled: true,
               show_split_grouped: false, show_balance_updates: true, preview_features_enabled: true }, key: create_api_key(user))

      assert_response :success, role
      assert_equal [ role, "Ada", nil ], response.parsed_body.values_at("role", "first_name", "last_name")
      user.reload
      assert_equal [ "de", "balance_desc", true ], [ user.locale, user.default_account_order, user.rule_prompts_disabled ]
      assert_not user.show_split_grouped?
      assert user.show_balance_updates?
      assert user.preview_features_enabled?
    end
    assert_equal "User", users(:empty).reload.first_name
  end

  test "keeps what was not sent" do
    @user.update!(preferences: { "section_order" => [ "net_worth_chart" ], "show_balance_updates" => true })

    update(show_split_grouped: false)

    assert_equal({ "section_order" => [ "net_worth_chart" ], "show_balance_updates" => true, "show_split_grouped" => false }, @user.reload.preferences)
    assert_equal "Bob", @user.first_name
  end

  test "saves no session and counts as no sign-in" do
    @user.update_columns(last_login_at: 3.days.ago)

    assert_no_changes -> { [ Session.count, @user.reload.last_login_at ] } do
      update(first_name: "Ada", preview_features_enabled: true)
      assert_response :success
    end
  end

  test "goes back to the language of the browser" do
    @user.update!(locale: "de")

    update(locale: nil)

    assert_response :success
    assert_nil @user.reload.locale
  end

  test "switching preview features syncs the manual loans once" do
    loan = accounts(:loan)

    assert_difference -> { loan.syncs.count }, 1 do
      2.times { update(preview_features_enabled: true) }
    end
  end

  test "switches AI off and on again" do
    User.any_instance.stubs(:ai_available?).returns(true)

    update(ai_enabled: false)
    assert_equal false, response.parsed_body["ai_enabled"]
    assert_not @user.reload.ai_enabled

    update(ai_enabled: true)
    assert_equal true, response.parsed_body["ai_enabled"]
    assert @user.reload.ai_enabled
  end

  test "does not switch AI on where the server has none" do
    @user.update!(ai_enabled: false)
    User.any_instance.stubs(:ai_available?).returns(false)

    update(ai_enabled: true)

    assert_api_error :forbidden, "ai_unavailable"
    assert_not @user.reload.ai_enabled
  end

  test "guests cannot switch AI, which they always have" do
    key = create_api_key(users(:intro_user))

    update({ ai_enabled: false }, key: key)

    assert_api_error :forbidden, "forbidden"
    get api_v1_current_user_url, headers: api_headers(key)
    assert_not_includes response.parsed_body["changeable_fields"], "ai_enabled"
  end

  test "refuses values the web does not offer" do
    [ { locale: "xx" }, { locale: "" }, { locale: "en-BORK" }, { default_account_order: "random" }, { show_split_grouped: "maybe" },
      { ai_enabled: "true" }, { preview_features_enabled: nil }, { first_name: 5 } ].each do |changes|
      assert_no_changes -> { @user.reload.attributes } do
        update(changes)
      end
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "ignores what is not a setting" do
    update(first_name: "Ada", role: "super_admin", email: "other@example.com", family_id: families(:empty).id)

    assert_response :success
    @user.reload
    assert_equal [ "admin", "bob@bobdylan.com", families(:dylan_family).id ], [ @user.role, @user.email, @user.family_id ]

    update(role: "super_admin")
    assert_response :bad_request
  end

  test "reading needs the read scope and changing the write scope" do
    get api_v1_current_user_url
    assert_response :unauthorized

    patch api_v1_current_user_url, params: { user: { first_name: "Ada" } }, as: :json
    assert_response :unauthorized

    read_key = create_api_key(@user, "read")
    get api_v1_current_user_url, headers: api_headers(read_key)
    assert_response :success
    update({ first_name: "Ada" }, key: read_key)
    assert_api_error :forbidden, "insufficient_scope"
    assert_equal "Bob", @user.reload.first_name
  end

  private

    def update(changes = {}, key: @key, **settings)
      patch api_v1_current_user_url, params: { user: { **changes, **settings } }, headers: api_headers(key), as: :json
    end

    def api_headers(key)
      { "X-Api-Key" => key.plain_key }
    end
end
