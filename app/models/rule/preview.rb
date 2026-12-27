# What a rule matches now, without changing anything. The count covers the whole
# family, as the rule does; the sample only holds transactions in accounts the
# user can see.
class Rule::Preview
  def initialize(rule, user:, sample_size:)
    @rule = rule
    @user = user
    @sample_size = sample_size
  end

  # @raise [Rule::SafeRegex::TimeoutError] when a pattern takes too long, like
  #   the other methods
  def match_count
    @match_count ||= matches.count
  end

  def visible_match_count
    @visible_match_count ||= visible_matches.count
  end

  # Newest first.
  def sample
    @sample ||= visible_matches
      .includes(:category, :merchant, entry: :account)
      .order("entries.date DESC, entries.id DESC")
      .limit(sample_size)
      .to_a
  end

  private
    attr_reader :rule, :user, :sample_size

    def matches
      @matches ||= rule.matching_resources
    end

    def visible_matches
      matches.where(entries: { account_id: rule.family.accounts.accessible_by(user).select(:id) })
    end
end
