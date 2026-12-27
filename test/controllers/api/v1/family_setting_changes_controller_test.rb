# frozen_string_literal: true

require "test_helper"

class Api::V1::FamilySettingChangesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  MEMBER_CHANGES = {
    name: "Our home", currency: "EUR", country: "DE", date_format: "%d.%m.%Y",
    timezone: "Europe/Berlin", locale: "de", month_start_day: 15
  }.freeze
  ADMIN_CHANGES = {
    moniker: "Group", default_account_sharing: "private", investment_contributions_as_spending: false,
    auto_generate_transaction_names: true
  }.freeze
  PREVIEW_CHANGES = { personal_budgets: true, household_budget_enabled: false, manual_reconciliation: true }.freeze

  setup do
    @admin = users(:family_admin)
    @member = users(:family_member)
    @family = @admin.family
    @family.update!(default_account_sharing: "shared")
    @guest = @family.users.create!(email: "guest@example.com", password: user_password_test, role: "guest", onboarded_at: Time.current)
  end

  test "every role changes what the web lets everyone change" do
    [ @admin, @member, @guest ].each do |user|
      @family.update!(name: "Before", currency: "USD", month_start_day: 1)
      update(user, MEMBER_CHANGES)

      assert_response :success, user.role
      assert_equal MEMBER_CHANGES.values, response.parsed_body.symbolize_keys.values_at(*MEMBER_CHANGES.keys)
      assert_equal MEMBER_CHANGES, @family.reload.attributes.symbolize_keys.slice(*MEMBER_CHANGES.keys)
    end
  end

  test "only admins change the rest" do
    show_preview_features_to @admin, @member, @guest

    { **ADMIN_CHANGES, **PREVIEW_CHANGES, enabled_currencies: %w[USD EUR] }.each do |setting, choice|
      [ @member, @guest ].each do |user|
        assert_no_changes -> { @family.reload.attributes } do
          update(user, name: "Smuggled", setting => choice)
        end
        assert_api_error :forbidden, "forbidden"
      end

      update(@admin, setting => choice)
      assert_response :success, setting
      assert_equal choice, response.parsed_body[setting.to_s]
    end
  end

  test "the web refuses and accepts the same" do
    show_preview_features_to @admin, @member, @guest
    changes = { **MEMBER_CHANGES, **ADMIN_CHANGES.except(:auto_generate_transaction_names), **PREVIEW_CHANGES, enabled_currencies: %w[USD EUR] }

    [ @admin, @member, @guest ].product(changes.to_a).each do |user, (setting, choice)|
      through_api = saved_by { update(user, setting => choice) }
      through_web = saved_by do
        sign_in user
        patch user_url(user), params: { user: { family_attributes: { id: @family.id, setting => choice } } }
      end

      assert_equal through_web, through_api, "#{user.role}: #{setting}"
    end
  end

  test "a member may send along what only admins change when it stays the same" do
    update(@member, name: "Our home", moniker: @family.moniker, default_account_sharing: "shared")

    assert_response :success
  end

  test "the preview settings need preview features, as on the web's page" do
    PREVIEW_CHANGES.each do |setting, choice|
      assert_no_changes(-> { @family.reload.attributes }) { update(@admin, setting => choice) }
      assert_api_error :forbidden, "feature_disabled"
    end
  end

  test "tells each role what it may change" do
    # The web shows the name to everyone, but locked
    everyones = MEMBER_CHANGES.keys.map(&:to_s) - [ "name" ]
    admins = everyones + [ "name" ] + ADMIN_CHANGES.keys.map(&:to_s) + [ "enabled_currencies" ]

    assert_equal [ "member", everyones.sort ], changeable_by(@member)
    assert_equal [ "guest", everyones.sort ], changeable_by(@guest)
    assert_equal [ "admin", admins.sort ], changeable_by(@admin)

    show_preview_features_to @admin, @member
    assert_equal [ "member", everyones.sort ], changeable_by(@member)
    assert_equal [ "admin", (admins + PREVIEW_CHANGES.keys.map(&:to_s)).sort ], changeable_by(@admin)
  end

  test "refuses values the web does not offer" do
    show_preview_features_to @admin
    invalid = {
      name: 5, currency: "XYZ", country: "Atlantis", date_format: "%s", timezone: "Mars/Olympus", locale: "xx",
      month_start_day: 29, moniker: "Clan", default_account_sharing: "all", personal_budgets: "maybe",
      auto_generate_transaction_names: nil
    }

    [ *invalid.to_a, [ :month_start_day, "15th" ], [ :timezone, "" ], [ :enabled_currencies, [] ], [ :enabled_currencies, %w[USD XYZ] ] ].each do |setting, choice|
      assert_no_changes -> { @family.reload.attributes }, "#{setting}: #{choice.inspect}" do
        update(@admin, setting => choice)
      end
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "keeps the base currency among the enabled ones" do
    update(@admin, enabled_currencies: %w[EUR])

    assert_equal %w[USD EUR], @family.reload.enabled_currency_codes
  end

  test "changes the own household only" do
    other = families(:empty)

    assert_no_changes -> { other.reload.attributes } do
      update(@admin, id: other.id, name: "Our home")
    end
    assert_equal "Our home", @family.reload.name
  end

  test "needs the write scope and something to change" do
    patch api_v1_family_settings_url, params: { family: { name: "Our home" } }, as: :json
    assert_response :unauthorized

    update(@admin, name: "Our home", scope: "read")
    assert_api_error :forbidden, "insufficient_scope"

    update(@admin, {})
    assert_response :bad_request
  end

  private

    def show_preview_features_to(*users)
      users.each { |user| user.update_preview_features_enabled(true) }
    end

    def update(user, changes = {}, scope: "read_write", **settings)
      patch api_v1_family_settings_url, params: { family: { **changes, **settings } }, headers: api_headers(create_api_key(user, scope)), as: :json
    end

    def saved_by
      saved = nil
      Family.transaction(requires_new: true) do
        yield
        saved = @family.reload.attributes.except("updated_at")
        raise ActiveRecord::Rollback
      end
      @family.reload
      saved
    end

    def changeable_by(user)
      get api_v1_family_settings_url, headers: api_headers(create_api_key(user, "read"))
      body = response.parsed_body
      [ body["role"], body["changeable_fields"].sort ]
    end

    def api_headers(key)
      { "X-Api-Key" => key.plain_key }
    end
end
