# Sets up a month's budget from the last one of the same owner, for one member.
# The month's budget may not exist yet: only #copy! creates it.
class Budget::MonthCopy
  class Refused < StandardError
    attr_reader :reason

    def initialize(reason)
      @reason = reason
      super(I18n.t("budgets.copy_previous.#{reason}"))
    end
  end

  class << self
    # One per budget of that month the viewer could set up this way.
    def available_for(viewer, date:)
      owners = [ nil, viewer, *viewer.budget_owners_shared_with_me.order(:id) ]
      owners.map { |owner| new(viewer: viewer, owner: owner, date: date) }.select(&:available?)
    end
  end

  attr_reader :owner

  # `owner` is nil for the household budget.
  def initialize(viewer:, owner:, date:)
    @viewer = viewer
    @owner = owner
    @date = date
  end

  # The month's budget, unsaved when there is none yet.
  def target
    @target ||= begin
      start_date, end_date = Budget.period_for(date, family: family)
      period = { start_date: start_date, end_date: end_date, user_id: owner&.id }
      family.budgets.find_by(period) || Budget.new(**period, family_id: family.id, currency: family.currency)
    end
  end

  def source
    @source ||= target.most_recent_initialized_budget
  end

  def available?
    editable? && in_range? && !target.initialized? && source.present?
  end

  # Whether the viewer reaches this budget on the web and may change it.
  def editable?
    return !family.personal_budgets? || family.household_budget_enabled? if owner.nil?
    return family.personal_budgets? if owner == viewer

    # A member's shared budget is theirs to start
    target.persisted? && target.editable_by?(viewer)
  end

  def in_range?
    Budget.budget_date_valid?(date, family: family)
  end

  def copy!
    raise Refused.new(:already_initialized) if target.initialized?
    raise Refused.new(:no_source) unless source

    budget = bootstrapped_target
    budget.with_lock do
      # Someone else may have set it up since
      raise Refused.new(:already_initialized) if budget.initialized?

      budget.copy_from!(source)
    end
    budget
  end

  private
    attr_reader :viewer, :date

    def family
      viewer.family
    end

    def bootstrapped_target
      return target if owner && owner != viewer

      Budget.find_or_bootstrap(family, start_date: date, user: viewer, household: owner.nil?)
    end
end
