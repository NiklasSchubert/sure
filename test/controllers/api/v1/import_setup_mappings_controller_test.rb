# frozen_string_literal: true

require "test_helper"

class Api::V1::ImportSetupMappingsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  FILE = <<~CSV
    date,amount,category,tags,account
    2024-05-15,-45.99,Brand new,first|second,Main
    someday,10,Brand new,first,Main
    2024-05-17,1500.00,,,
  CSV

  setup do
    @family = families(:dylan_family)
    @account = accounts(:depository)
    @key = create_api_key(users(:family_admin))
    setup = Import::Setup.start!(family: @family, type: "TransactionImport", content: FILE)
    setup.configure!(
      "date_col_label" => "date", "amount_col_label" => "amount", "category_col_label" => "category", "tags_col_label" => "tags",
      "account_col_label" => "account", "date_format" => "%Y-%m-%d", "number_format" => "1,234.56",
      "amount_type_strategy" => "signed_amount", "signage_convention" => "inflows_positive"
    )
    @import = setup.import
  end

  test "lists the values of a step and where they can go" do
    get_mappings("categories")
    assert_response :success
    assert_equal [ [ "", 1, false, nil, false ], [ "Brand new", 2, true, nil, false ] ],
      data.map { |mapping| mapping.values_at("value", "rows_count", "create", "target", "open") }
    assert_equal true, meta["creates_records"]
    subcategory = categories(:subcategory)
    assert_includes meta["options"], { "id" => subcategory.id, "name" => subcategory.name, "parent_name" => subcategory.parent.name }

    get_mappings("tags")
    assert_equal [ [ "", 1 ], [ "first", 2 ], [ "second", 1 ] ], data.map { |mapping| mapping.values_at("value", "rows_count") }

    get_mappings("accounts")
    assert_equal [ [ "", true ], [ "Main", false ] ], data.map { |mapping| mapping.values_at("value", "open") }

    get_mappings("account_types")
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "sends a value to an existing record, to a new one or nowhere" do
    category = categories(:food_and_drink)
    choose("Brand new", target_id: category.id)
    assert_response :success
    assert_equal({ "id" => category.id, "name" => category.name }, data["target"])
    assert_not data["create"]

    choose("Brand new", create: true)
    assert_equal [ true, nil ], data.values_at("create", "target")

    choose("Brand new")
    assert_equal [ false, nil, false ], data.values_at("create", "target", "open")

    choose("Brand new", target_id: SecureRandom.uuid)
    assert_api_error :unprocessable_entity, "unknown_target"
    choose("Main")
    assert_api_error :unprocessable_entity, "validation_failed"
  end

  test "an account type is chosen by its name" do
    setup = Import::Setup.start!(family: @family, type: "AccountImport", content: "kind,name,balance\nChecking,Main,10\n")
    setup.configure!("entity_type_col_label" => "kind", "name_col_label" => "name", "amount_col_label" => "balance")
    @import = setup.import

    get_mappings("account_types")
    assert_equal [ "Checking", true ], data.sole.values_at("value", "open")
    assert_equal Accountable::TYPES, meta["options"].pluck("id")

    choose("Checking", target_id: "Depository")
    assert_equal [ "Depository", false ], [ data.dig("target", "id"), data["open"] ]
    choose("Checking", target_id: "Family")
    assert_api_error :unprocessable_entity, "unknown_target"
    assert @import.reload.publishable?
  end

  test "offers only accounts the user can write to" do
    readable = accounts(:credit_card)
    member = key_for_share(@account, "full_control")
    readable.account_shares.where(user: users(:family_member)).destroy_all
    readable.share_with!(users(:family_member), permission: "read_only")

    get_mappings("accounts", key: member)
    assert_includes meta["options"].pluck("id"), @account.id
    assert_not_includes meta["options"].pluck("id"), readable.id

    choose("Main", key: member, target_id: readable.id)
    assert_api_error :unprocessable_entity, "unknown_target"

    mapping("Main").choose!(mappable_id: readable.id)
    get_mappings("accounts", key: member)
    assert_equal [ readable.name, true ], [ data.last.dig("target", "name"), data.last["open"] ]

    mapping("Main").choose!(mappable_id: accounts(:other_asset).id)
    get_mappings("accounts", key: member)
    assert_equal [ nil, true ], data.last.values_at("target", "open")
  end

  test "guests see that they cannot create categories" do
    get_mappings("categories", key: create_api_key(family_guest))

    assert_equal false, meta["creates_records"]
    assert_equal [ false, true ], data.pluck("open")
  end

  test "changes nothing once the import is published" do
    @import.update!(status: :complete)

    choose("Brand new")

    assert_api_error :conflict, "already_published"
    assert mapping("Brand new").create_when_empty
  end

  test "other families, read-only keys and missing keys are refused" do
    outsider = create_api_key(users(:empty))
    reader = create_api_key(users(:family_admin), "read", source: "mobile")

    get_mappings("tags", key: outsider)
    assert_api_error :not_found, "record_not_found"
    get_mappings("tags", key: reader)
    assert_response :success
    choose("Brand new", key: outsider)
    assert_api_error :not_found, "record_not_found"
    choose("Brand new", key: reader)
    assert_api_error :forbidden, "insufficient_scope"
    get "#{path}/mappings"
    assert_response :unauthorized
  end

  private

    def path
      "/api/v1/imports/#{@import.id}/setup"
    end

    def get_mappings(step, key: @key)
      get "#{path}/mappings", params: { step: step }, headers: api_headers(key)
    end

    def choose(value, key: @key, **target)
      patch "#{path}/mappings/#{mapping(value).id}", params: target, headers: api_headers(key), as: :json
    end

    def mapping(value)
      @import.mappings.find_by!(key: value)
    end

    def data
      JSON.parse(response.body)["data"]
    end

    def meta
      JSON.parse(response.body)["meta"]
    end
end
