# The one place that decides which merchant a reported name stands for in a family.
# Everything that assigns merchants on its own asks here: bank syncs, the AI, the
# copying from similar transactions and the preview.
class Merchant::NameResolver
  # reason says in JSON types what decided, and is kept with the transaction.
  Decision = Data.define(:merchant_id, :reason) do
    def alias_id
      reason["alias_id"]
    end
  end

  def initialize(family)
    @family = family
  end

  def none?
    aliases.empty?
  end

  # Whether a rule or a remembered merge is about the name, even if they disagree.
  def decided_by_user?(name)
    normalized = MerchantAlias.normalize(name)
    aliases_from_user.any? { |merchant_alias| merchant_alias.matches?(normalized) }
  end

  # Known spellings of brands only decide about names the user said nothing about.
  # The user's rules also apply to the merchant that either leads to. Rules
  # lead no further, so names cannot go in circles.
  #
  # @param transaction_name only counts without a merchant name, and only for the
  #   user's own rules
  # @return [Decision, nil] nil when nothing or nothing unambiguous matches
  def resolve(merchant_name:, transaction_name: nil)
    if merchant_name.present?
      chosen = decide(decided_by_user?(merchant_name) ? aliases_from_user : brand_spellings, merchant_name)
      return if chosen.nil?

      rule = decide(user_rules, chosen.merchant.name) unless chosen.from_user?
      return decision(chosen, matched_on: "merchant_name") if rule.nil? || rule.merchant_id == chosen.merchant_id

      via = { "via_merchant_id" => chosen.merchant_id, "via_merchant_name" => chosen.merchant.name }
      decision(rule, matched_on: "merchant_name", **via)
    elsif transaction_name.present?
      rule = decide(user_rules, transaction_name)
      decision(rule, matched_on: "transaction_name") if rule
    end
  end

  private
    attr_reader :family

    def aliases
      @aliases ||= begin
        aliases = family.merchant_aliases.includes(:merchant).order(:id)
        (family.auto_merge_merchants? ? aliases : aliases.where.not(origin: "brand")).to_a
      end
    end

    def aliases_from_user
      @aliases_from_user ||= aliases.reject(&:from_brand?)
    end

    def brand_spellings
      @brand_spellings ||= aliases.select(&:from_brand?)
    end

    def user_rules
      @user_rules ||= aliases.select(&:from_user?)
    end

    def decide(candidates, name)
      return if candidates.empty?

      best = most_specific(candidates, MerchantAlias.normalize(name))
      best.first if best.map(&:merchant_id).uniq.one?
    end

    def decision(chosen, **details)
      reason = { "alias_id" => chosen.id, "match_kind" => chosen.match_kind, "name" => chosen.name }
      reason = reason.merge("origin" => "brand", "confidence" => "certain") if chosen.from_brand?
      Decision.new(merchant_id: chosen.merchant_id, reason: reason.merge(details.stringify_keys))
    end

    def most_specific(candidates, normalized)
      matching = candidates.select { |candidate| candidate.matches?(normalized) }
      rank = ->(candidate) { [ MerchantAlias::MATCH_KINDS.index(candidate.match_kind), -candidate.normalized_name.length ] }
      matching.group_by(&rank).min_by(&:first)&.last || []
    end
end
