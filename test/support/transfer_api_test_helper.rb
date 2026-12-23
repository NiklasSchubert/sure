# Accounts, keys and requests shared by the tests of the transfer endpoints.
module TransferApiTestHelper
  def set_up_transfer_api
    @user = users(:family_admin)
    @member = users(:family_member)
    @family = @user.family
    @checking = create_account("Checking")
    @savings = create_account("Savings")
  end

  def create_account(name, owner: users(:family_admin), currency: "USD", accountable: Depository.new, balance: 1000)
    owner.family.accounts.create!(name: name, owner: owner, balance: balance, currency: currency, accountable: accountable)
      .tap { |account| account.account_shares.delete_all }
  end

  def book_transfer(from: @checking, to: @savings, amount: 100, **options)
    Transfer::Creator.new(
      family: from.family, source_account_id: from.id, destination_account_id: to.id,
      date: Date.current, amount: amount, **options
    ).create
  end

  def share(account, permission, with: @member)
    AccountShare.create!(account: account, user: with, permission: permission)
  end

  def headers_for(user, scope: "read_write")
    @keys ||= {}
    key = @keys[[ user.id, scope ]] ||= begin
      user.api_keys.active.destroy_all
      ApiKey.create!(user: user, name: "Transfers #{scope}", scopes: [ scope ], source: "mobile", display_key: "test_#{SecureRandom.hex(12)}")
    end
    Redis.new.del("api_rate_limit:#{key.id}")
    { "X-Api-Key" => key.display_key }
  end

  def response_json
    JSON.parse(response.body)
  end
end
