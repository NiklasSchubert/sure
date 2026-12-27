# Merchants that are probably the same, for a user to decide: names that begin like
# a well-known brand's or are too short to be sure of, and names that look alike.
# Guests get none, as they may not merge.
class Merchant::Suggestions
  include Enumerable

  # brand is nil when target is not certain to be one, or only the names look alike.
  Suggestion = Data.define(:merchant, :target, :brand, :transactions_count)

  def initialize(family, user:)
    @family = family
    @user = user
  end

  delegate :each, :size, :empty?, to: :suggestions

  # @return [Suggestion, nil] what to ask about the merchant itself
  def for_merchant(merchant)
    return if merchant.nil? || user.guest?

    own = open_merchants.find { |open_merchant| open_merchant.id == merchant.id }
    suggestion_for(own, look_alikes: dedup.similar_to(own)) if own
  end

  # @param instead_of [Merchant, nil] the merchant that was suggested, when the user
  #   chose another
  # @raise [Merchant::Merger::RecurringSeriesConflictError]
  def merge!(merchant, target, instead_of: nil)
    RejectedMerchantMerge.transaction do
      reject!(merchant, instead_of) if instead_of && instead_of != target
      Merchant::Merger.new(family: family, target_merchant: target, source_merchants: [ merchant ]).merge!
    end
  end

  def reject!(merchant, target)
    RejectedMerchantMerge.remember!(family, merchant.name, target.name, *shared_brands(merchant, target).map(&:name))
  end

  # The merchants an answer can be about
  def answerable_merchants
    family.assignable_merchants_for(user)
  end

  private
    attr_reader :family, :user

    def roster
      @roster ||= Merchant::Roster.new(family, user: user)
    end

    def suggestions
      @suggestions ||= user.guest? ? [] : find_suggestions
    end

    def find_suggestions
      open_merchants.filter_map { |merchant| suggestion_for(merchant, look_alikes: look_alikes.fetch(merchant, [])) }
        .sort_by { |suggestion| [ -suggestion.transactions_count, suggestion.merchant.name ] }
    end

    def open_merchants
      @open_merchants ||= roster.in_order_of_preference.reject { |merchant| roster.led_elsewhere?(merchant) || merged_soon?(merchant) }
    end

    def merged_soon?(merchant)
      return false unless family.auto_merge_merchants? && roster.certain_brand(merchant)

      @merged_soon_ids ||= Merchant::BrandMatcher.new(family).matches.map { |match| match.merchant.id }.to_set
      @merged_soon_ids.include?(merchant.id)
    end

    def suggestion_for(merchant, look_alikes:)
      preferred = candidates(merchant, look_alikes).sort_by { |candidate| positions.fetch(candidate.id) }
        .take_while { |candidate| positions.fetch(candidate.id) < positions.fetch(merchant.id) }
      target = preferred.find { |candidate| !roster.rejected?(merchant, candidate, shared_brands(merchant, candidate)) }
      return if target.nil?

      Suggestion.new(
        merchant: merchant, target: target, brand: ([ roster.certain_brand(target) ] & brands(merchant)).first,
        transactions_count: roster.transactions_count(merchant)
      )
    end

    def candidates(merchant, look_alikes)
      of_brands = brands(merchant).flat_map { |brand| merchants_by_brand.fetch(brand, []) }
      (of_brands + look_alikes).uniq.reject { |candidate| candidate == merchant || different_brands?(merchant, candidate) }
    end

    def positions
      @positions ||= open_merchants.each_with_index.to_h { |merchant, index| [ merchant.id, index ] }
    end

    def brands(merchant)
      roster.identity(merchant)&.brands || []
    end

    # Without those that only begin like the brand: "GOOGLE *TINDER" is no Google
    def merchants_by_brand
      @merchants_by_brand ||= open_merchants.select { |merchant| roster.identity(merchant)&.complete? }.flat_map { |merchant| brands(merchant).map { |brand| [ brand, merchant ] } }
        .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
    end

    def shared_brands(merchant, other)
      brands(merchant) & brands(other)
    end

    def different_brands?(merchant, other)
      certain = [ merchant, other ].filter_map { |one| roster.certain_brand(one) }
      certain.many? && !certain.first.related_to?(certain.last)
    end

    def dedup
      @dedup ||= WeeklyCleanup::MerchantDedup.new(open_merchants)
    end

    def look_alikes
      @look_alikes ||= dedup.similar_pairs
        .flat_map { |merchant, other| [ [ merchant, other ], [ other, merchant ] ] }
        .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
    end
end
