# Finds the hold a booked transaction settles when their amounts differ a
# little. A foreign-currency card payment is held at an estimated rate and books
# days later at the final one, often under a differently formatted or even
# unrelated name, so a differing name does not rule a hold out.
class EnableBankingEntry::FxPendingMatch
  DATE_WINDOW_DAYS = 8
  MAX_BOOKED_BELOW_PENDING = BigDecimal("0.005")
  MAX_BOOKED_ABOVE_PENDING = BigDecimal("0.02")
  NAME_PREFIX_LENGTH = 6

  def initialize(account, date:, amount:, currency:, name:)
    @account = account
    @date = date
    @amount = BigDecimal(amount.to_s)
    @currency = currency
    @name = name
  end

  # @return [Entry, nil] nil when no hold fits, or several fit equally well
  def entry
    find_entry.tap do |match|
      Rails.logger.info("FX-tolerant match: pending entry #{match.id} (#{match.amount}) for a booked #{amount} #{currency}") if match
    end
  end

  private

    attr_reader :account, :date, :amount, :currency, :name

    def find_entry
      candidates = holds_within_tolerance
      return candidates.first if candidates.size <= 1

      same_name = with_same_name_prefix(candidates)
      return same_name.first if same_name.size == 1

      closest_in_amount(same_name.presence || candidates)
    end

    def holds_within_tolerance
      account.entries.pending
        .where(source: "enable_banking", currency: currency, excluded: false)
        .where(date: (date - DATE_WINDOW_DAYS.days)..date)
        .where(amount: signed_pending_range)
        .to_a
    end

    def signed_pending_range
      bounds = [ amount / (1 + MAX_BOOKED_ABOVE_PENDING), amount / (1 - MAX_BOOKED_BELOW_PENDING) ]
      bounds.min..bounds.max
    end

    def with_same_name_prefix(candidates)
      booked_prefix = name_prefix(name)
      return [] if booked_prefix.empty?

      candidates.select { |candidate| name_prefix(candidate.name) == booked_prefix }
    end

    def name_prefix(text)
      text.to_s.downcase.gsub(/[^a-z0-9]/, "").first(NAME_PREFIX_LENGTH)
    end

    def closest_in_amount(candidates)
      closest, runner_up = candidates.sort_by { |candidate| distance(candidate) }
      closest if distance(closest) < distance(runner_up)
    end

    def distance(candidate)
      (candidate.amount - amount).abs
    end
end
