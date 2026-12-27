require "test_helper"

class MerchantAlias::DataTransferTest < ActiveSupport::TestCase
  include EntriesTestHelper, MerchantAliasTestHelper

  setup do
    @family = families(:dylan_family)
    @netflix = merchants(:netflix)
    @unused_bank_merchant = bank_merchant("Not on a transaction")
    add_rule("contains", "netflix", @netflix)
    add_rule("exact", "ローソン", @unused_bank_merchant, family: @family)
    RejectedMerchantMerge.remember!(@family, "Rewe Berlin", "Rewe")
  end

  test "an export can be imported again, also twice" do
    ndjson = exported_ndjson
    records = ndjson.lines.select { |line| JSON.parse(line)["type"].in?(%w[Merchant MerchantMatching ProviderMerchant MerchantAlias RejectedMerchantMerge]) }.join
    assert_empty SureImport::Preflight.new(family: @family, content: records).call.errors

    target = Family.create!(name: "Import target")
    2.times { Family::DataImporter.new(target, records).import! }

    imported = target.merchant_aliases.order(:match_kind)
    assert_equal [ [ "contains", "netflix", "user", "Netflix" ], [ "exact", "ローソン", "user", @unused_bank_merchant.name ] ],
                 imported.map { |rule| [ rule.match_kind, rule.name, rule.origin, rule.merchant.name ] }
    assert_equal target, imported.first.merchant.family
    assert_equal [ [ "Rewe", "Rewe Berlin" ] ], target.rejected_merchant_merges.pluck(:name, :other_name)
  end

  test "the off switch and a removed website of a brand survive an export" do
    lidl = @family.merchants.create!(name: "Lidl")
    Merchant::BrandMatcher.new(@family).apply!
    assert_equal "lidl.de", lidl.reload.website_url
    lidl.update!(website_url: nil)
    @family.update!(auto_merge_merchants: false)
    records = exported_ndjson.lines.select { |line| JSON.parse(line)["type"].in?(%w[Merchant MerchantMatching]) }.join
    assert_empty SureImport::Preflight.new(family: @family, content: records).call.errors

    target = Family.create!(name: "Import target")
    2.times { Family::DataImporter.new(target, records).import! }
    assert_not target.reload.auto_merge_merchants?

    target.update!(auto_merge_merchants: true)
    Merchant::BrandMatcher.new(target).apply!
    assert_nil target.merchants.find_by!(name: "Lidl").website_url
  end

  test "an export with the switch on turns nothing on" do
    target = Family.create!(name: "Import target", auto_merge_merchants: false)
    Family::DataImporter.new(target, exported_ndjson.lines.select { |line| JSON.parse(line)["type"] == "MerchantMatching" }.join).import!

    assert_not target.reload.auto_merge_merchants?
  end

  test "resetting the financial data forgets the names of this family only" do
    theirs = add_rule("exact", "theirs", families(:empty).merchants.create!(name: "Theirs"))
    Provider::Registry.stubs(:plaid_provider_for_region).returns(nil)

    result = Family::FinancialDataReset.new(user: users(:family_admin), dry_run: false, confirmed: true).call

    assert_equal 2, result.deleted_counts[:merchant_aliases]
    assert_equal 1, result.deleted_counts[:rejected_merchant_merges]
    assert_equal [ theirs ], MerchantAlias.all.to_a
  end

  private
    def exported_ndjson
      archive = Zip::File.open_buffer(Family::DataExporter.new(@family).generate_export)
      archive.read("all.ndjson").force_encoding("UTF-8")
    end
end
