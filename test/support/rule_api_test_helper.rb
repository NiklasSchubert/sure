# frozen_string_literal: true

module RuleApiTestHelper
  private

    def create_api_key(user, scopes:, source: "web")
      api_key = ApiKey.create!(user: user, name: "Test #{scopes.first} key", scopes: scopes, source: source,
                               display_key: "test_#{SecureRandom.hex(8)}")
      Redis.new.del("api_rate_limit:#{api_key.id}")
      api_key
    end

    def set_up_api_keys
      @user = users(:family_admin)
      @family = @user.family
      @user.api_keys.active.destroy_all
      @headers = api_headers(create_api_key(@user, scopes: [ "read_write" ]))
      @read_only_headers = api_headers(create_api_key(@user, scopes: [ "read" ], source: "mobile"))
    end

    def guest_headers
      @guest_headers ||= api_headers(create_api_key(family_guest, scopes: [ "read_write" ]))
    end

    def member_headers
      @member_headers ||= api_headers(create_api_key(users(:family_member), scopes: [ "read_write" ]))
    end

    def create_rule(family: @family, text: "coffee", action: { action_type: "set_transaction_name", value: "Coffee" }, **attributes)
      rule = family.rules.new(resource_type: "transaction", **attributes)
      rule.conditions.build(condition_type: "transaction_name", operator: "like", value: text)
      rule.actions.build(action)
      rule.save!
      rule
    end

    def foreign_rule
      @foreign_rule ||= create_rule(family: families(:empty))
    end

    def assert_unprocessable(code = "unprocessable_entity")
      assert_response :unprocessable_entity
      body = response.parsed_body
      assert_equal code, body["error"]
      assert body["message"].present?
      assert_equal body["errors"].join(", "), body["message"]
    end

    # Requests that change something, by read-only keys, guests and nobody.
    def assert_writes_refused(*requests)
      { @read_only_headers => "insufficient_scope", guest_headers => "forbidden" }.each do |headers, error|
        requests.each do |request|
          request.call(headers)
          assert_response :forbidden
          assert_equal error, response.parsed_body["error"]
        end
      end

      requests.each do |request|
        request.call({})
        assert_response :unauthorized
      end
    end
end
