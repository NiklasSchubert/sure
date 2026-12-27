require "test_helper"

class ProviderMerchant::EnhancerTest < ActiveSupport::TestCase
  include EntriesTestHelper, ProviderTestHelper, ActiveJob::TestHelper, MerchantAliasTestHelper

  setup do
    use_ai_routes
    @family = families(:dylan_family)
    @account = @family.accounts.create!(name: "Enhancer test", balance: 100, currency: "USD", accountable: Depository.new)
    @llm_provider = mock
    Provider::Registry.stubs(:get_provider).with(:openai).returns(@llm_provider)
    Setting.stubs(:brand_fetch_client_id).returns("test_client_id")
    Setting.stubs(:brand_fetch_logo_size).returns(40)
  end

  test "batches holds one LLM call's worth of merchants each" do
    3.times do |i|
      merchant = ProviderMerchant.create!(source: "lunchflow", name: "Shop #{i}", provider_merchant_id: "lf_shop_#{i}")
      create_transaction(account: @account, name: "Shop #{i}", merchant: merchant)
    end
    unenhanced = @family.assigned_merchants.where(type: "ProviderMerchant", website_url: [ nil, "" ]).pluck(:id)

    with_env_overrides("LLM_MAX_ITEMS_PER_CALL" => "2") do
      batches = ProviderMerchant::Enhancer.new(@family).batches

      assert_equal (unenhanced.size / 2.0).ceil, batches.size
      assert batches.all? { |ids| ids.size <= 2 }
      assert_equal unenhanced.sort, batches.flatten.sort
    end
  end

  test "sends nothing while no family admin has turned AI on" do
    @family.users.update_all(ai_enabled: false)
    merchant = ProviderMerchant.create!(source: "lunchflow", name: "Shop", provider_merchant_id: "lf_shop")
    create_transaction(account: @account, name: "Shop", merchant: merchant)
    @llm_provider.expects(:enhance_provider_merchants).never

    assert_empty ProviderMerchant::Enhancer.new(@family).batches
    assert_equal 0, ProviderMerchant::Enhancer.new(@family).enhance[:enhanced]
  end

  test "enhance with merchant_ids sends only those merchants" do
    first, second = 2.times.map do |i|
      ProviderMerchant.create!(source: "lunchflow", name: "Shop #{i}", provider_merchant_id: "lf_shop_#{i}").tap do |merchant|
        create_transaction(account: @account, name: "Shop #{i}", merchant: merchant)
      end
    end

    @llm_provider.expects(:enhance_provider_merchants).with do |*_args, **kwargs|
      kwargs[:merchants].map { |m| m[:id] } == [ first.id ]
    end.returns(provider_success_response([])).once

    ProviderMerchant::Enhancer.new(@family, merchant_ids: [ first.id ]).enhance
    assert_nil second.reload.website_url
  end

  test "enhances provider merchants with website and logo" do
    merchant = ProviderMerchant.create!(source: "lunchflow", name: "Walmart", provider_merchant_id: "lf_walmart")
    create_transaction(account: @account, name: "Walmart purchase", merchant: merchant)

    provider_response = provider_success_response([
      EnhancedMerchant.new(merchant_id: merchant.id, business_url: "walmart.com")
    ])

    @llm_provider.expects(:enhance_provider_merchants).returns(provider_response).once

    result = ProviderMerchant::Enhancer.new(@family).enhance

    assert_equal 1, result[:enhanced]
    assert_equal "walmart.com", merchant.reload.website_url
    assert_equal "https://cdn.brandfetch.io/walmart.com/icon/fallback/lettermark/w/40/h/40?c=test_client_id", merchant.logo_url
  end

  test "skips merchants when LLM returns null" do
    merchant = ProviderMerchant.create!(source: "lunchflow", name: "Local Diner", provider_merchant_id: "lf_local")
    create_transaction(account: @account, name: "Local diner", merchant: merchant)

    provider_response = provider_success_response([
      EnhancedMerchant.new(merchant_id: merchant.id, business_url: nil)
    ])

    @llm_provider.expects(:enhance_provider_merchants).returns(provider_response).once

    result = ProviderMerchant::Enhancer.new(@family).enhance

    assert_equal 0, result[:enhanced]
    assert_nil merchant.reload.website_url
  end

  test "deduplicates merchants by website_url" do
    lunchflow_merchant = ProviderMerchant.create!(source: "lunchflow", name: "Walmart", provider_merchant_id: "lf_walmart")
    ai_merchant = ProviderMerchant.create!(source: "ai", name: "Walmart", website_url: "walmart.com",
      logo_url: "https://cdn.brandfetch.io/walmart.com/icon/fallback/lettermark/w/40/h/40?c=test_client_id")

    txn1 = create_transaction(account: @account, name: "Walmart purchase 1", merchant: lunchflow_merchant).transaction
    txn2 = create_transaction(account: @account, name: "Walmart purchase 2", merchant: ai_merchant).transaction

    provider_response = provider_success_response([
      EnhancedMerchant.new(merchant_id: lunchflow_merchant.id, business_url: "walmart.com")
    ])

    @llm_provider.expects(:enhance_provider_merchants).returns(provider_response).once

    result = ProviderMerchant::Enhancer.new(@family).enhance

    assert_equal 1, result[:enhanced]
    assert_equal 1, result[:deduplicated]
    assert_equal "walmart.com", lunchflow_merchant.reload.website_url

    # AI merchant's transactions should be reassigned to the lunchflow merchant
    assert_equal lunchflow_merchant.id, txn2.reload.merchant_id
    assert_equal lunchflow_merchant.id, txn1.reload.merchant_id
  end

  test "saves the website but keeps merchants apart that the family declined to merge" do
    lidl, travel = bank_merchants("Lidl", "Lidl Reisen")
    RejectedMerchantMerge.remember!(@family, "Lidl Reisen", "Lidl")

    assert_equal 2, enhance_with_website(lidl, travel)[:enhanced]
    assert_equal [ "lidl.example" ] * 2, [ lidl, travel ].map { |merchant| merchant.reload.website_url }
    assert_kept lidl, travel
  end

  test "merges the others that share the website of a declined pair" do
    travel, lidl, other = bank_merchants("Lidl Reisen", "Lidl", "Liddl Filiale")
    [ travel, other ].each { |merchant| merchant.update!(website_url: "lidl.example") }
    RejectedMerchantMerge.remember!(@family, "Lidl Reisen", "Lidl")

    assert_equal 1, enhance_with_website(lidl)[:deduplicated]
    assert_kept travel, lidl
    assert_equal lidl, merchant_of(other)
  end

  test "two that differ do not meet in a third merchant" do
    travel, lidl, other = bank_merchants("Lidl Reisen", "Lidl", "Liddl Filiale")
    travel.update!(website_url: "lidl.example", created_at: 2.days.ago)
    lidl.update!(website_url: "lidl.example", created_at: 1.day.ago)
    RejectedMerchantMerge.remember!(@family, "Lidl Reisen", "Lidl")

    assert_equal 1, enhance_with_website(other)[:deduplicated]
    assert_equal other, merchant_of(travel)
    assert_kept lidl
  end

  test "the answer of another family does not count" do
    lidl, travel = bank_merchants("Lidl", "Lidl Reisen")
    travel.update!(website_url: "lidl.example")
    RejectedMerchantMerge.remember!(families(:empty), "Lidl Reisen", "Lidl")

    assert_equal 1, enhance_with_website(lidl)[:deduplicated]
    assert_equal lidl, merchant_of(travel)
  end

  test "a declined pair stays apart when the bank syncs again" do
    lidl, travel = bank_merchants("Lidl", "Lidl Reisen")
    RejectedMerchantMerge.remember!(@family, "Lidl Reisen", "Lidl")
    enhance_with_website(lidl, travel)

    again = [ lidl, travel ].map { |merchant| import_from_bank("again #{merchant.name}", merchant: merchant, account: @account) }
    ProviderMerchant::Enhancer.new(@family.reload).enhance
    Merchant::BrandMatcher.new(@family).apply!

    assert_equal [ lidl, travel ], again.map { |transaction| transaction.reload.merchant }
    assert_kept lidl, travel
  end

  test "leaves merchants alone that the user made a rule for or merged others into" do
    lidl, by_rule, with_merged, merged = bank_merchants("Lidl", "Discounter", "Supermarkt", "Kiosk")
    add_rule("starts_with", "discou", by_rule, family: @family)
    merge_merchants(merged, into: with_merged, family: @family)
    [ by_rule, with_merged ].each { |merchant| merchant.update!(website_url: "lidl.example") }

    assert_equal 0, enhance_with_website(lidl)[:deduplicated]
    assert_kept lidl, by_rule, with_merged

    with_merged.update!(website_url: nil)
    assert_equal 0, enhance_with_website(with_merged)[:deduplicated]
    assert_kept lidl, by_rule, with_merged
  end

  test "returns zero counts when no LLM provider" do
    # No provider configured: preferred_llm_provider checks both before nil.
    Provider::Registry.stubs(:get_provider).with(:openai).returns(nil)
    Provider::Registry.stubs(:get_provider).with(:anthropic).returns(nil)

    result = ProviderMerchant::Enhancer.new(@family).enhance

    assert_equal 0, result[:enhanced]
    assert_equal 0, result[:deduplicated]
  end

  test "returns zero counts when no unenhanced merchants" do
    result = ProviderMerchant::Enhancer.new(@family).enhance

    assert_equal 0, result[:enhanced]
    assert_equal 0, result[:deduplicated]
  end

  test "skips merchants that already have website_url" do
    merchant = ProviderMerchant.create!(source: "lunchflow", name: "Amazon", provider_merchant_id: "lf_amazon", website_url: "amazon.com")
    create_transaction(account: @account, name: "Amazon order", merchant: merchant)

    # Should not call LLM because no merchants need enhancement
    @llm_provider.expects(:enhance_provider_merchants).never

    result = ProviderMerchant::Enhancer.new(@family).enhance

    assert_equal 0, result[:enhanced]
  end

  # Issue #2925: a website that arrived before Brandfetch was configured left the
  # merchant without a logo, and the enhancer never selected it again.
  test "backfills logos for merchants that already have a website without calling the LLM" do
    merchant = ProviderMerchant.create!(source: "akahu", name: "Amazon", provider_merchant_id: "ak_amazon", website_url: "amazon.com")
    merchant.update_column(:logo_url, nil)
    create_transaction(account: @account, name: "Amazon order", merchant: merchant)

    @llm_provider.expects(:enhance_provider_merchants).never

    result = ProviderMerchant::Enhancer.new(@family).enhance

    assert_equal 1, result[:logos]
    assert_equal "https://cdn.brandfetch.io/amazon.com/icon/fallback/lettermark/w/40/h/40?c=test_client_id", merchant.reload.logo_url
  end

  test "backfills logos without an LLM provider" do
    Provider::Registry.stubs(:get_provider).with(:openai).returns(nil)
    Provider::Registry.stubs(:get_provider).with(:anthropic).returns(nil)
    merchant = ProviderMerchant.create!(source: "ai", name: "Amazon", website_url: "amazon.com")
    merchant.update_column(:logo_url, nil)
    create_transaction(account: @account, name: "Amazon order", merchant: merchant)

    result = ProviderMerchant::Enhancer.new(@family).enhance

    assert_equal 1, result[:logos]
    assert merchant.reload.logo_url.present?
  end

  # A logo backfill failure is cosmetic and must not abort the enhance run —
  # otherwise it would skip LLM enhancement and deduplication for the family.
  test "a logo backfill failure does not prevent enhancement" do
    merchant = ProviderMerchant.create!(source: "lunchflow", name: "Walmart", provider_merchant_id: "lf_walmart")
    create_transaction(account: @account, name: "Walmart purchase", merchant: merchant)
    ProviderMerchant.stubs(:backfill_logos).raises(StandardError, "boom")

    provider_response = provider_success_response([
      EnhancedMerchant.new(merchant_id: merchant.id, business_url: "walmart.com")
    ])
    @llm_provider.expects(:enhance_provider_merchants).returns(provider_response).once

    result = ProviderMerchant::Enhancer.new(@family).enhance

    assert_equal 0, result[:logos]
    assert_equal 1, result[:enhanced]
    assert_equal "walmart.com", merchant.reload.website_url
  end

  test "keeps a provider-supplied logo when adding the website" do
    merchant = ProviderMerchant.create!(source: "coinstats", name: "Binance", provider_merchant_id: "cs_binance", logo_url: "https://coinstats.app/binance.png")
    create_transaction(account: @account, name: "Binance transfer", merchant: merchant)

    provider_response = provider_success_response([
      EnhancedMerchant.new(merchant_id: merchant.id, business_url: "binance.com")
    ])
    @llm_provider.expects(:enhance_provider_merchants).returns(provider_response).once

    result = ProviderMerchant::Enhancer.new(@family).enhance

    assert_equal 1, result[:enhanced]
    assert_equal "binance.com", merchant.reload.website_url
    assert_equal "https://coinstats.app/binance.png", merchant.logo_url
  end

  private
    EnhancedMerchant = Provider::LlmConcept::EnhancedMerchant

    def bank_merchants(*names)
      names.map { |name| bank_merchant(name).tap { |merchant| import_from_bank(name, merchant: merchant, account: @account) } }
    end

    def enhance_with_website(*merchants)
      found = merchants.map { |merchant| EnhancedMerchant.new(merchant_id: merchant.id, business_url: "lidl.example") }
      @llm_provider.expects(:enhance_provider_merchants).returns(provider_success_response(found))
      ProviderMerchant::Enhancer.new(@family.reload, merchant_ids: merchants.map(&:id)).enhance
    end

    # Of the transaction the bank first reported under it
    def merchant_of(merchant)
      @account.entries.find_by!(external_id: merchant.name).transaction.merchant
    end

    def assert_kept(*merchants)
      assert_equal merchants, merchants.map { |merchant| merchant_of(merchant) }
    end
end
