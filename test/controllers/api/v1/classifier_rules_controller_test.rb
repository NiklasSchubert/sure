# frozen_string_literal: true

require "test_helper"

class Api::V1::ClassifierRulesControllerTest < ActionDispatch::IntegrationTest
  include SettingsApiTestHelper

  setup do
    Family::CLASSIFIER_ACTION_TYPES.each { |action_type| @family.classifier_rules(action_type).destroy_all }
  end

  test "lists both switches" do
    @family.add_classifier_rule!("bayes_categorize")

    get "/api/v1/classifier_rules", headers: key_headers(@admin, "read")

    assert_response :success
    rules = response.parsed_body["classifier_rules"].index_by { |rule| rule["id"] }
    assert_equal Family::CLASSIFIER_ACTION_TYPES.sort, rules.keys.sort
    assert_equal [ true, true ], rules["bayes_categorize"].values_at("active", "exists")
    assert_equal [ false, false ], rules["fill_similar_merchants"].values_at("active", "exists")
  end

  test "switches the rule off and on" do
    @family.add_classifier_rule!("bayes_categorize")

    [ false, true ].each do |active|
      switch @admin, "bayes_categorize", active: active
      assert_response :success
      assert_equal active, response.parsed_body["active"]
      assert_equal active, @family.classifier_rule_active?("bayes_categorize")
    end
  end

  test "asks before it adds a missing rule" do
    assert_no_difference("Rule.count") { switch @admin, "bayes_categorize", active: true }
    assert_api_error :conflict, "rule_missing"

    assert_difference("Rule.count", 1) { switch @admin, "bayes_categorize", active: true, add_missing_rule: true }
    assert_response :success
    assert @family.classifier_rule_active?("bayes_categorize")
  end

  test "refuses what is no switch" do
    switch @admin, "auto_categorize", active: true
    assert_api_error :not_found, "record_not_found"

    [ {}, { active: "true" }, { active: true, add_missing_rule: "yes" } ].each do |params|
      assert_no_difference("Rule.count") { switch @admin, "bayes_categorize", **params }
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "is for admins with the right scope" do
    [ @member, @guest ].each do |user|
      get "/api/v1/classifier_rules", headers: key_headers(user, "read")
      assert_api_error :forbidden, "forbidden"
      assert_no_difference("Rule.count") { switch user, "bayes_categorize", active: true, add_missing_rule: true }
      assert_api_error :forbidden, "forbidden"
    end

    patch "/api/v1/classifier_rules/bayes_categorize", params: { active: false }, headers: key_headers(@admin, "read"), as: :json
    assert_response :forbidden
  end

  private

    def switch(user, action_type, **params)
      patch "/api/v1/classifier_rules/#{action_type}", params: params, headers: key_headers(user), as: :json
    end
end
