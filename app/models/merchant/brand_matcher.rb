# Lets the bank's spellings of a well-known brand stand for the one merchant the
# family has for it, once there is more than one.
#
# Only names that are certain to be the brand's count, and only merchants of banks
# are led to another. Merchant::Suggestions asks about everything else.
class Merchant::BrandMatcher
  WEBSITE_SOURCE = "brand_catalogue"

  Match = Data.define(:merchant, :target)

  # So that it is not filled in again, whatever the user does with it.
  def self.remember_website!(merchant)
    DataEnrichment.find_or_create_by!(enrichable: merchant, source: WEBSITE_SOURCE, attribute_name: "website_url") do |enrichment|
      enrichment.value = merchant.website_url
    end
  end

  def initialize(family)
    @family = family
  end

  # @return [Array<Match>]
  def matches
    @matches ||= roster.merchants.filter_map { |merchant| match_for(merchant) }
  end

  # Each match is complete in itself, so this can stop anywhere and run again.
  #
  # @return [Integer] how many transactions changed
  def apply!
    return 0 unless family.auto_merge_merchants?

    fill_in_websites!
    matches.sum { |match| apply_match!(match) }
  end

  private
    attr_reader :family

    def roster
      @roster ||= Merchant::Roster.new(family)
    end

    def match_for(merchant)
      brand = roster.certain_brand(merchant)
      return if brand.nil? || merchant.is_a?(FamilyMerchant) || kept_by_user?(merchant)

      target = target_for(brand)
      return if target.nil? || target.id == merchant.id || roster.rejected?(merchant, target, [ brand ])

      Match.new(merchant: merchant, target: target)
    end

    # The user decided about its name, or merged others into it.
    def kept_by_user?(merchant)
      roster.decided_by_user?(merchant) || user_aliases.any? { |merchant_alias| merchant_alias.merchant_id == merchant.id }
    end

    # Several merchants the family has for one brand are kept apart on purpose, for
    # all we know.
    def target_for(brand)
      @targets ||= {}
      @targets.fetch(brand) do
        related = merchants_by_brand.filter_map { |own_brand, merchants| merchants if own_brand.related_to?(brand) }.flatten.uniq
        own = merchants_by_brand.fetch(brand, []).presence || related
        @targets[brand] = own.any? ? (own.first if own.one?) : preferred_bank_merchant(brand)
      end
    end

    # Those the family made, and those it chose for a spelling of the brand.
    def merchants_by_brand
      @merchants_by_brand ||= begin
        made = roster.merchants.grep(FamilyMerchant).reject { |merchant| roster.led_elsewhere?(merchant) }
          .map { |merchant| [ roster.certain_brand(merchant), merchant ] }
        chosen = user_aliases.select { |merchant_alias| merchant_alias.match_kind == "exact" }.map do |merchant_alias|
          identity = Merchant::BrandCatalogue.identify(merchant_alias.name)
          [ (identity.brand if identity&.certain?), merchant_alias.merchant ]
        end
        (made + chosen).select(&:first).group_by(&:first).transform_values { |pairs| pairs.map(&:last).uniq }
      end
    end

    def user_aliases
      @user_aliases ||= family.merchant_aliases.where.not(origin: "brand").includes(:merchant).to_a
    end

    def preferred_bank_merchant(brand)
      roster.in_order_of_preference.find { |merchant| roster.certain_brand(merchant) == brand && !roster.decided_by_user?(merchant) }
    end

    def apply_match!(match)
      MerchantAlias.transaction(requires_new: true) do
        # Unlike a plain lock, it lets others add rows that refer to the family
        family.lock!("FOR NO KEY UPDATE")
        normalized_name = MerchantAlias.normalize(match.merchant.name)
        aliases = family.merchant_aliases.where(match_kind: "exact", normalized_name: normalized_name)
          .or(family.merchant_aliases.where(origin: "brand", merchant: match.merchant)).order(:id).lock.to_a
        next 0 unless still_wanted?(match)

        spelling = aliases.find { |merchant_alias| merchant_alias.match_kind == "exact" && merchant_alias.normalized_name == normalized_name }
        spelling ||= family.merchant_aliases.new(match_kind: "exact", origin: "brand", name: match.merchant.name)
        followers = aliases - [ spelling ]

        spellings = [ spelling, *followers ].uniq
        spellings.each { |merchant_alias| merchant_alias.update!(merchant: match.target) }
        spellings.sum { |merchant_alias| MerchantAlias::ExistingTransactions.new(merchant_alias, user: nil, merchant: match.merchant).apply! }
      end
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid, ActiveRecord::InvalidForeignKey => e
      # Another request changed the same merchants meanwhile; the next run sees the result
      Rails.logger.warn("Skipped a brand match for family #{family.id}: #{e.class}")
      0
    end

    # Finding all matches takes a while, in which the user may have decided otherwise.
    def still_wanted?(match)
      return false unless family.auto_merge_merchants?

      now = Merchant::Roster.new(family)
      merchants_led_to_by_user = family.merchant_aliases.where.not(origin: "brand").where(merchant: match.merchant)
      !now.decided_by_user?(match.merchant) && merchants_led_to_by_user.none? && !now.led_elsewhere?(match.target) &&
        !now.rejected?(match.merchant, match.target, [ roster.certain_brand(match.merchant) ])
    end

    # Once per merchant, so that a website the user removes stays away. The logo
    # follows the website, so a merchant that has one stays as it is.
    def fill_in_websites!
      without_website = roster.merchants.grep(FamilyMerchant).select do |merchant|
        merchant.website_url.blank? && merchant.logo_url.blank? && roster.certain_brand(merchant)&.website
      end
      filled_ids = DataEnrichment.where(enrichable_type: "Merchant", enrichable_id: without_website, attribute_name: "website_url", source: WEBSITE_SOURCE)
        .pluck(:enrichable_id).to_set
      without_website.each { |merchant| fill_in_website!(merchant) unless filled_ids.include?(merchant.id) }
    end

    def fill_in_website!(merchant)
      website = roster.certain_brand(merchant).website
      merchant.with_lock do
        next if merchant.website_url.present? || merchant.logo_url.present?

        merchant.update!(website_url: website)
        self.class.remember_website!(merchant)
      end
    rescue ActiveRecord::RecordNotFound, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      Rails.logger.warn("Skipped the website of merchant #{merchant.id}: #{e.class}")
    end
end
