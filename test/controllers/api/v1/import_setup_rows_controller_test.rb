# frozen_string_literal: true

require "test_helper"

class Api::V1::ImportSetupRowsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  FILE = <<~CSV
    date,amount,category,tags,account
    2024-05-15,-45.99,Brand new,first|second,Main
    someday,10,Brand new,third,Main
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

  test "lists the rows page by page, and only those with problems" do
    get_rows(per_page: 2)
    assert_response :success
    assert_equal [ 1, 2 ], data.pluck("row_number")
    assert_equal({ "page" => 1, "per_page" => 2, "total_count" => 3, "total_pages" => 2 }, meta)

    get_rows(invalid: true)
    assert_equal [ 2 ], data.pluck("row_number")
    assert_equal [ "someday", "10" ], data.sole["values"].values_at("date", "amount")
    assert_equal [ "date" ], data.sole["invalid_fields"]
    assert_equal 1, meta["total_count"]
  end

  test "corrects a row" do
    change_row(date: "2024-05-16", name: "Fixed", currency: "USD", source_row_number: 9)

    assert_response :success
    assert_equal [ 2, "2024-05-16", "Fixed" ], [ data["row_number"], *data["values"].values_at("date", "name") ]
    assert_empty data["invalid_fields"]
    assert_empty Import::Setup.new(@import.reload).invalid_rows
  end

  test "a row with more values than columns has to be looked at" do
    [ "TransactionImport", "MerchantImport" ].each do |type|
      content = { "TransactionImport" => "date,amount\n2024-05-15,1,50\n2024-05-16,2,\n2024-05-17,3\n", "MerchantImport" => "name,color\nA,B,#fff\nC,#fff,\nD\n" }.fetch(type)
      setup = Import::Setup.start!(family: @family, type: type, content: content)
      setup.configure!(type == "MerchantImport" ? {} : {
        "date_col_label" => "date", "amount_col_label" => "amount", "date_format" => "%Y-%m-%d", "signage_convention" => "inflows_positive"
      })
      @import = setup.import

      get_rows
      assert_equal [ true, false, false ], data.pluck("extra_values"), type
      assert_equal [ 1 ], data.select { |row| row["invalid_fields"].any? }.pluck("row_number")
      assert_includes data.first["errors"], "The row has more values than the file has columns"
    end

    @import = Import::Setup.start!(family: @family, type: "TransactionImport", content: "date,amount\n2024-05-15,1,50\n").then do |setup|
      setup.configure!("date_col_label" => "date", "amount_col_label" => "amount", "date_format" => "%Y-%m-%d", "signage_convention" => "inflows_positive")
      setup.import
    end
    patch "#{path}/rows/#{@import.rows.sole.id}", params: { date: "2024-05-15", amount: "1.50" }, headers: api_headers(@key), as: :json
    assert_equal [ false, [] ], data.values_at("extra_values", "errors")
  end

  test "correcting or leaving out a row keeps the assignments" do
    food = categories(:food_and_drink)
    @import.mappings.categories.find_by!(key: "Brand new").choose!(mappable_id: food.id)

    change_row(date: "2024-05-16")
    assert_equal food, @import.reload.mappings.categories.mappable_for("Brand new")
    leave_out_row
    assert_equal food, @import.reload.mappings.categories.mappable_for("Brand new")
  end

  test "leaves a row out until the file is read again" do
    assert_includes tags_to_assign, "third"
    leave_out_row
    assert_response :no_content
    assert_equal [ 2, 2 ], [ @import.reload.rows_count, @import.rows.count ]
    assert_equal [ "", "first", "second" ], tags_to_assign

    leave_out_row
    assert_api_error :not_found, "record_not_found"

    @import.configure!({})
    assert_equal 3, @import.reload.rows_count
  end

  test "changes nothing once the import is published" do
    @import.update!(status: :complete)

    [ -> { change_row(name: "Late") }, -> { leave_out_row } ].each do |request|
      request.call
      assert_api_error :conflict, "already_published"
    end
    assert_equal 3, @import.rows.count
  end

  test "other families, read-only keys and missing keys are refused" do
    outsider = create_api_key(users(:empty))
    reader = create_api_key(users(:family_admin), "read", source: "mobile")

    get_rows(key: outsider)
    assert_api_error :not_found, "record_not_found"
    get_rows(key: reader)
    assert_response :success

    [ ->(key) { change_row(key: key, name: "x") }, ->(key) { leave_out_row(key: key) } ].each do |request|
      request.call(outsider)
      assert_api_error :not_found, "record_not_found"
      request.call(reader)
      assert_api_error :forbidden, "insufficient_scope"
    end
    get "#{path}/rows"
    assert_response :unauthorized
  end

  private

    def path
      "/api/v1/imports/#{@import.id}/setup"
    end

    def get_rows(key: @key, **query)
      get "#{path}/rows", params: query, headers: api_headers(key)
    end

    def tags_to_assign
      Import::TagMapping.for_import(@import).pluck(:key).sort
    end

    def bad_row_id
      @bad_row_id ||= @import.rows.find_by!(source_row_number: 2).id
    end

    def change_row(key: @key, **values)
      patch "#{path}/rows/#{bad_row_id}", params: values, headers: api_headers(key), as: :json
    end

    def leave_out_row(key: @key)
      delete "#{path}/rows/#{bad_row_id}", headers: api_headers(key)
    end

    def data
      JSON.parse(response.body)["data"]
    end

    def meta
      JSON.parse(response.body)["meta"]
    end
end
