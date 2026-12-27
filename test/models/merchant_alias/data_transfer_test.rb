require "test_helper"

class MerchantAlias::DataTransferTest < ActiveSupport::TestCase
  include EntriesTestHelper, MerchantAliasTestHelper

  setup do
    @family = families(:dylan_family)
    @netflix = merchants(:netflix)
    @unused_bank_merchant = bank_merchant("Not on a transaction")
    add_rule("contains", "netflix", @netflix)
    add_rule("exact", "ローソン", @unused_bank_merchant, family: @family)
  end

  test "an export can be imported again, also twice" do
    ndjson = exported_ndjson
    records = ndjson.lines.select { |line| JSON.parse(line)["type"].in?(%w[Merchant ProviderMerchant MerchantAlias]) }.join
    assert_empty SureImport::Preflight.new(family: @family, content: records).call.errors

    target = Family.create!(name: "Import target")
    2.times { Family::DataImporter.new(target, records).import! }

    imported = target.merchant_aliases.order(:match_kind)
    assert_equal [ [ "contains", "netflix", "user", "Netflix" ], [ "exact", "ローソン", "user", @unused_bank_merchant.name ] ],
                 imported.map { |rule| [ rule.match_kind, rule.name, rule.origin, rule.merchant.name ] }
    assert_equal target, imported.first.merchant.family
  end

  test "resetting the financial data forgets the names of this family only" do
    theirs = add_rule("exact", "theirs", families(:empty).merchants.create!(name: "Theirs"))
    Provider::Registry.stubs(:plaid_provider_for_region).returns(nil)

    result = Family::FinancialDataReset.new(user: users(:family_admin), dry_run: false, confirmed: true).call

    assert_equal 2, result.deleted_counts[:merchant_aliases]
    assert_equal [ theirs ], MerchantAlias.all.to_a
  end

  private
    def exported_ndjson
      archive = Zip::File.open_buffer(Family::DataExporter.new(@family).generate_export)
      archive.read("all.ndjson").force_encoding("UTF-8")
    end
end
