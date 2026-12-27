# frozen_string_literal: true

require "test_helper"

class Api::V1::MerchantAliasesControllerTest < ActionDispatch::IntegrationTest
  include MerchantAliasTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @user.api_keys.active.destroy_all
    @headers = headers_for(@user)
    @read_only_headers = headers_for(@user, scopes: [ "read" ], source: "mobile")

    @netflix = merchants(:netflix)
    @bank_netflix = bank_merchant("NETFLIX.COM 8812")
    @existing = import_from_bank("existing", merchant: @bank_netflix)
    @rule = add_rule("contains", "netflix", @netflix)
  end

  test "index lists the family's names with their merchants" do
    add_rule("contains", "theirs", families(:empty).merchants.create!(name: "Theirs"))
    { @read_only_headers => true, headers_for(family_guest, scopes: [ "read" ]) => false }.each do |headers, can_change|
      get api_v1_merchant_aliases_url, headers: headers

      assert_response :success
      assert_equal [ can_change, true ], response.parsed_body.values_at("can_change", "auto_merge")
      listed = response.parsed_body.fetch("merchant_aliases").sole
      assert_equal %w[created_at id match_kind merchant name origin updated_at], listed.keys.sort
      assert_equal [ @rule.id, "contains", "netflix", "user" ], listed.values_at("id", "match_kind", "name", "origin")
      assert_equal @netflix.name, listed.dig("merchant", "name")
    end
  end

  test "index loads the logos of all merchants at once" do
    amazon = merchants(:amazon)
    add_rule("contains", "amazon", amazon)
    [ @netflix, amazon ].each { |merchant| merchant.update_columns(website_domain: "#{merchant.id}.example") }

    assert_queries_match(/FROM "(website_logos|active_storage_attachments)"/, count: 0) do
      get api_v1_merchant_aliases_url, headers: @headers
    end
    assert_equal 2, response.parsed_body.fetch("merchant_aliases").size
  end

  test "create, update and destroy" do
    create_rule(match_kind: "exact", name: "Nflx", merchant_id: @netflix.id)
    assert_response :created
    created = @family.merchant_aliases.find(response.parsed_body["id"])
    assert_equal [ "exact", "Nflx", "user", @netflix ], [ created.match_kind, created.name, created.origin, created.merchant ]

    patch api_v1_merchant_alias_url(created), params: { merchant_alias: { name: "Nflx 2" } }, headers: @headers, as: :json
    assert_response :success
    assert_equal [ "exact", "Nflx 2", @netflix ], created.reload.then { |rule| [ rule.match_kind, rule.name, rule.merchant ] }

    delete api_v1_merchant_alias_url(created), headers: @headers
    assert_response :no_content
    assert_not MerchantAlias.exists?(created.id)
  end

  test "a remembered merge only becomes a rule when something changes" do
    MerchantAlias.remember_merge!(@family, sources: [ bank_merchant("Movie Service") ], target: @netflix)
    merged = @family.merchant_aliases.find_by!(origin: "merge")
    unchanged = { match_kind: "exact", name: "Movie Service", merchant_id: @netflix.id }

    { unchanged => "merge", unchanged.merge(name: "Movie Services") => "user" }.each do |attributes, origin|
      patch api_v1_merchant_alias_url(merged), params: { merchant_alias: attributes }, headers: @headers, as: :json
      assert_response :success
      assert_equal origin, response.parsed_body["origin"]
    end
  end

  test "refuses names in use, unknown kinds and merchants the user cannot choose" do
    foreign = families(:empty).merchants.create!(name: "Foreign")
    valid = { match_kind: "contains", name: "Shop", merchant_id: @netflix.id }

    [ { name: "NETFLIX" }, { name: "x" }, { match_kind: "regex" }, { merchant_id: foreign.id }, { merchant_id: "x" }, { merchant_id: nil } ].each do |invalid|
      assert_no_difference("MerchantAlias.count") { create_rule(**valid, **invalid) }
      assert_response :unprocessable_entity
      assert_predicate response.parsed_body["message"], :present?
    end
  end

  test "destroy only undoes past matches when asked to" do
    [ [ "", @netflix ], [ "?undo=true", @bank_netflix ] ].each do |query, expected|
      rule = @family.merchant_aliases.first || add_rule("contains", "netflix", @netflix)
      rule.existing_transactions(@user).apply!

      delete "#{api_v1_merchant_alias_url(rule)}#{query}", headers: @headers
      assert_response :no_content
      assert_equal expected, @existing.reload.merchant
      @existing.update!(merchant: @bank_netflix)
    end
  end

  test "guests, read-only keys and missing keys cannot change rules" do
    { headers_for(family_guest) => :forbidden, @read_only_headers => :forbidden, {} => :unauthorized }.each do |headers, status|
      assert_no_difference "MerchantAlias.count" do
        each_change(@rule, headers) { assert_response status }
      end
    end
    get api_v1_merchant_alias_existing_transactions_url(@rule), headers: headers_for(family_guest, scopes: [ "read" ], source: "mobile")
    assert_response :forbidden
    assert_equal @bank_netflix, @existing.reload.merchant
  end

  test "members may change rules, but not those of other families" do
    member = users(:family_member)
    member.api_keys.active.destroy_all
    headers = headers_for(member)
    create_rule(match_kind: "contains", name: "shop", merchant_id: @netflix.id, headers: headers)
    assert_response :created

    theirs = add_rule("contains", "theirs", families(:empty).merchants.create!(name: "Theirs"))
    each_change(theirs, headers, except_create: true) { assert_response :not_found }
    get api_v1_merchant_alias_existing_transactions_url("x"), headers: headers
    assert_response :not_found
  end

  private

    def create_rule(headers: @headers, **attributes)
      post api_v1_merchant_aliases_url, params: { merchant_alias: attributes }, headers: headers, as: :json
    end

    def each_change(rule, headers, except_create: false)
      unless except_create
        create_rule(match_kind: "exact", name: "x", merchant_id: @netflix.id, headers: headers)
        yield
      end
      patch api_v1_merchant_alias_url(rule), params: { merchant_alias: { name: "x" } }, headers: headers, as: :json
      yield
      delete api_v1_merchant_alias_url(rule), headers: headers
      yield
      post api_v1_merchant_alias_existing_transactions_url(rule), headers: headers
      yield
      delete api_v1_merchant_alias_existing_transactions_url(rule), headers: headers
      yield
    end
end
