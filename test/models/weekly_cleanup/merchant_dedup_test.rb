require "test_helper"

class WeeklyCleanup::MerchantDedupTest < ActiveSupport::TestCase
  MerchantStub = Data.define(:name)

  test "normalizes case, punctuation, business suffixes, and store numbers" do
    assert_equal "whole foods", WeeklyCleanup::MerchantDedup.normalize("Whole Foods, Inc.")
    assert_equal "target", WeeklyCleanup::MerchantDedup.normalize("TARGET #1234")
    assert_equal "at and t", WeeklyCleanup::MerchantDedup.normalize("AT&T")
    assert_equal "shell", WeeklyCleanup::MerchantDedup.normalize("Shell LLC")
  end

  test "clusters obvious duplicates and reports coverage" do
    merchants = [
      "Whole Foods", "Whole Foods Market, Inc.", "WHOLE FOODS #512",
      "Netflix", "Netflix.com",
      "Shell", "Chevron", "Trader Joe's"
    ].map { |n| MerchantStub.new(n) }

    result = WeeklyCleanup::MerchantDedup.call(merchants)

    assert_equal 8, result.total
    cluster_sets = result.clusters.map { |c| c.members.map(&:name).sort }
    assert cluster_sets.any? { |s| s.include?("Whole Foods") && s.include?("WHOLE FOODS #512") }
    assert cluster_sets.any? { |s| s.include?("Netflix") && s.include?("Netflix.com") }
    # Distinct brands never cluster together
    assert cluster_sets.flatten.none? { |n| n == "Shell" && cluster_sets.any? { |s| s.include?("Chevron") && s.include?("Shell") } }
    assert_equal result.clustered, result.clusters.sum { |c| c.members.size }
    assert result.coverage_pct > 0
  end

  test "handles empty input" do
    result = WeeklyCleanup::MerchantDedup.call([])
    assert_equal 0, result.total
    assert_equal 0, result.coverage_pct
    assert_empty result.clusters
  end

  test "does not cluster unrelated short names" do
    merchants = [ "Apple", "Applebees", "Amazon" ].map { |n| MerchantStub.new(n) }
    result = WeeklyCleanup::MerchantDedup.call(merchants)
    assert_empty result.clusters
  end

  test "clusters German and Japanese names" do
    merchants = [ "Müller", "MUELLER GmbH", "ローソン", "ﾛｰｿﾝ", "Käserei Öztürk", "全日空" ].map { |name| MerchantStub.new(name) }

    names = WeeklyCleanup::MerchantDedup.call(merchants).clusters.map { |cluster| cluster.members.map(&:name).sort }

    assert_equal [ [ "MUELLER GmbH", "Müller" ], [ "ローソン", "ﾛｰｿﾝ" ] ], names.sort
  end

  test "a word that very many merchants have is no reason to compare them" do
    merchants = Array.new(WeeklyCleanup::MerchantDedup::MAX_SHARING_WORD + 1) { |i| MerchantStub.new("Restaurant #{("a".."zz").to_a[i]}") }
    twins = [ "Restaurant Zum Hirschen", "Restaurant Zum Hirsch" ].map { |name| MerchantStub.new(name) }

    assert_equal [ twins ], WeeklyCleanup::MerchantDedup.new(merchants + twins).similar_pairs
    assert_equal [ twins.last ], WeeklyCleanup::MerchantDedup.new(merchants + twins).similar_to(twins.first)
  end

  test "clusters names that differ only in spaces" do
    merchants = [ "Mc Donalds", "McDonald's" ].map { |name| MerchantStub.new(name) }

    assert_equal 1, WeeklyCleanup::MerchantDedup.call(merchants).clusters.size
  end
end
