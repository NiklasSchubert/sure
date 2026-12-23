# Keys, members and answers for tests of endpoints below /api/v1/accounts/:id.
module AccountApiTestHelper
  private

    def create_api_key(user, scope = "read_write", source: "web")
      user.api_keys.active.where(source: source).destroy_all
      ApiKey.create!(
        user: user, name: "Test #{scope}", scopes: [ scope ], source: source,
        display_key: "test_#{SecureRandom.hex(8)}"
      ).tap { |key| Redis.new.del("api_rate_limit:#{key.id}") }
    end

    def key_for_share(account, permission)
      member = users(:family_member)
      account.account_shares.where(user: member).destroy_all
      account.share_with!(member, permission: permission)
      create_api_key(member)
    end

    def assert_api_error(status, code)
      assert_response status
      body = JSON.parse(response.body)
      assert_equal code, body["error"]
      assert body["message"].present?
    end
end
