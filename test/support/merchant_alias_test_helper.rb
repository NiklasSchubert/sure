module MerchantAliasTestHelper
  def add_rule(match_kind, name, merchant, family: merchant.family)
    family.merchant_aliases.create!(match_kind: match_kind, name: name, merchant: merchant, origin: "user")
  end

  # Only merchants on a transaction can be merged, so those of a bank get one.
  def merge_merchants(*sources, into:, family: into.family)
    unassigned = [ *sources, into ].select { |merchant| merchant.is_a?(ProviderMerchant) && merchant.transactions.none? }
    unassigned.each { |merchant| create_transaction(merchant: merchant) }
    Merchant::Merger.new(family: family, target_merchant: into, source_merchants: sources).merge!
  end

  def bank_merchant(name, source: "simplefin")
    ProviderMerchant.find_or_create_by!(name: name, source: source)
  end

  def import_from_bank(id, merchant: nil, account: accounts(:depository), **attributes)
    Account::ProviderImportAdapter.new(account).import_transaction(
      **{ amount: 12, currency: "USD", date: Date.current, name: "Card payment" }.merge(attributes),
      external_id: id, source: "simplefin", merchant: merchant
    ).reload.transaction
  end

  def headers_for(user, scopes: [ "read_write" ], source: "web")
    api_key = user.api_keys.active.find_by(source: source) ||
      ApiKey.create!(user: user, name: "Test #{scopes.first} key", scopes: scopes, source: source, display_key: "test_#{SecureRandom.hex(8)}")
    Redis.new.del("api_rate_limit:#{api_key.id}")
    api_headers(api_key)
  end
end
