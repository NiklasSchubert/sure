# frozen_string_literal: true

require "test_helper"

class Api::V1::AccountFormsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  setup do
    @user = users(:family_admin)
    @api_key = create_api_key(@user, "read")
  end

  test "offers every type with its subtypes" do
    form = get_form
    assert_response :success

    types = form["account_types"].index_by { |type| type["account_type"] }
    assert_equal Accountable::TYPES.map(&:underscore).sort, types.keys.sort
    assert_equal "liability", types["loan"]["classification"]
    assert_equal Loan::SUBTYPES.keys, subtypes_of(types["loan"])
    assert_equal Investment::SUBTYPES.keys.sort, subtypes_of(types["investment"]).sort
    assert_empty types["credit_card"]["subtype_groups"]
  end

  test "offers the currencies the family uses" do
    @user.family.update!(currency: "USD", enabled_currencies: %w[EUR])
    form = get_form

    assert_equal "USD", form["default_currency"]
    assert_equal %w[EUR USD], form["currencies"].map { |currency| currency["code"] }.sort
  end

  test "names the choices in the requested language" do
    english = get_form["mileage_units"]
    german = get_form(locale: "de")["mileage_units"]

    assert_equal %w[mi km], german.map { |unit| unit["value"] }
    assert_not_equal english, german
  end

  test "requires authentication" do
    get "/api/v1/account_form"
    assert_response :unauthorized
  end

  private

    def subtypes_of(type)
      type["subtype_groups"].flat_map { |group| group["subtypes"].map { |subtype| subtype["value"] } }
    end

    def get_form(**query)
      get "/api/v1/account_form", params: query, headers: api_headers(@api_key)
      JSON.parse(response.body)
    end
end
