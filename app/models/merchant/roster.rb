# The merchants a family has, or one user may see, and what is known about them:
# the brand each name stands for and what the family already decided about it.
class Merchant::Roster
  def initialize(family, user: nil)
    @family = family
    @user = user
    @transactions = user ? transactions_visible_to(user) : family.transactions
  end

  def merchants
    @merchants ||= user ? family.assignable_merchants_for(user).to_a : all_merchants
  end

  def transactions_count(merchant)
    @transactions_counts ||= transactions.where(merchant_id: merchants.map(&:id)).group(:merchant_id).count
    @transactions_counts.fetch(merchant.id, 0)
  end

  # @return [Merchant::BrandCatalogue::Identity, nil]
  def identity(merchant)
    @identities ||= {}
    @identities.fetch(merchant.id) { |id| @identities[id] = Merchant::BrandCatalogue.identify(merchant.name) }
  end

  def certain_brand(merchant)
    identity(merchant)&.brand if identity(merchant)&.certain?
  end

  # The best to keep first: the family's own, then one that names already lead to,
  # then the brand's own spelling, then the one in use the most.
  def in_order_of_preference
    @in_order_of_preference ||= merchants.sort_by do |merchant|
      is_named_like_brand = identity(merchant)&.brands.to_a.any? { |brand| brand.name == merchant.name }
      [
        merchant.is_a?(FamilyMerchant) ? 0 : 1, alias_target_ids.include?(merchant.id) ? 0 : 1,
        is_named_like_brand ? 0 : 1, -transactions_count(merchant), merchant.name.length, merchant.id
      ]
    end
  end

  # Whether the name already stands for another merchant.
  def led_elsewhere?(merchant)
    decision = resolver.resolve(merchant_name: merchant.name)
    decision.present? && decision.merchant_id != merchant.id
  end

  def decided_by_user?(merchant)
    resolver.decided_by_user?(merchant.name)
  end

  # The user decided about its name, or merged others into it.
  def kept_by_user?(merchant)
    decided_by_user?(merchant) || user_alias_target_ids.include?(merchant.id)
  end

  def rejected?(merchant, target, brands = [])
    rejected_names?(merchant.name, target.name, brands)
  end

  # Whether the family said that two names, or the brands they stand for, differ.
  def kept_apart?(name, other_name)
    identities = [ name, other_name ].filter_map { |one| Merchant::BrandCatalogue.identify(one) }
    rejected_names?(name, other_name, identities.select(&:certain?).map(&:brand))
  end

  private
    attr_reader :family, :user, :transactions

    def all_merchants
      Merchant.where(id: family.transactions.where.not(merchant_id: nil).select(:merchant_id))
        .or(Merchant.where(family_id: family.id)).to_a
    end

    def transactions_visible_to(user)
      Transaction.joins(:entry).where(entries: { account_id: family.accounts.accessible_by(user).select(:id) })
    end

    def alias_target_ids
      @alias_target_ids ||= family.merchant_aliases.distinct.pluck(:merchant_id).to_set
    end

    def user_alias_target_ids
      @user_alias_target_ids ||= family.merchant_aliases.where.not(origin: "brand").distinct.pluck(:merchant_id).to_set
    end

    def rejected_names?(name, other_name, brands)
      pairs = [ [ name, other_name ], *brands.map(&:name).product([ name, other_name ]) ]
      pairs.any? { |pair| rejected_pairs.include?(RejectedMerchantMerge.pair(*pair)) }
    end

    def rejected_pairs
      @rejected_pairs ||= family.rejected_merchant_merges.pluck(:name, :other_name).to_set { |names| RejectedMerchantMerge.pair(*names) }
    end

    def resolver
      @resolver ||= Merchant::NameResolver.new(family)
    end
end
