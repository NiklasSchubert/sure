class MatchMerchantBrandsJob < ApplicationJob
  queue_as :low_priority

  def perform(family)
    Merchant::BrandMatcher.new(family).apply!
  end
end
