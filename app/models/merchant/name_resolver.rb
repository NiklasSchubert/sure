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

  # The user's rules also apply to the merchant a remembered merge leads to. Rules
  # lead no further, so names cannot go in circles.
  #
  # @param transaction_name only counts without a merchant name, and only for the
  #   user's own rules
  # @return [Decision, nil] nil when nothing or nothing unambiguous matches
  def resolve(merchant_name:, transaction_name: nil)
    if merchant_name.present?
      chosen = decide(aliases, merchant_name)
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
      @aliases ||= family.merchant_aliases.includes(:merchant).order(:id).to_a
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
      Decision.new(merchant_id: chosen.merchant_id, reason: reason.merge(details.stringify_keys))
    end

    def most_specific(candidates, normalized)
      matching = candidates.select { |candidate| candidate.matches?(normalized) }
      rank = ->(candidate) { [ MerchantAlias::MATCH_KINDS.index(candidate.match_kind), -candidate.normalized_name.length ] }
      matching.group_by(&rank).min_by(&:first)&.last || []
    end
end
