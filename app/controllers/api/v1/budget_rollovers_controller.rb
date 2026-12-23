# frozen_string_literal: true

# Switches a budget category's rollover on or off, as the web's budget form does.
class Api::V1::BudgetRolloversController < Api::V1::BaseController
  include Api::V1::BudgetLinesSharingTotal

  BOOLEANS = { true => true, "true" => true, false => false, "false" => false }.freeze

  before_action :ensure_write_scope
  before_action :refuse_uncategorized
  before_action :set_budget_category

  # PATCH /api/v1/budget_categories/:budget_category_id/rollover
  def update
    enabled = BOOLEANS[params.require(:enabled)]
    return render_validation_error("enabled must be true or false") if enabled.nil?

    BudgetCategory.transaction do
      lock_from_this_month_on
      @budget_category.reload
      @budget_category.update!(rollover_enabled: enabled)
      @budget_category.propagate_rollover_choice_forward!
    end

    budget = @budget_category.budget
    # Only after the choice has committed: the calculator takes an advisory
    # lock, and taking it while holding row locks can deadlock two requests.
    Budget::RolloverCalculator.new(family: budget.family, user: budget.user).recompute!

    @budget_categories = lines_sharing_a_total_with(@budget_category, budget: Budget.find(budget.id))
    render :update
  end

  private

    # In a fixed order, so that switching the same category in two months at
    # once waits instead of deadlocking.
    def lock_from_this_month_on
      budget = @budget_category.budget
      BudgetCategory
        .joins(:budget)
        .where(category_id: @budget_category.category_id)
        .where(budgets: { family_id: budget.family_id, user_id: budget.user_id, start_date: budget.start_date.. })
        .order("budgets.start_date")
        .lock("FOR UPDATE OF budget_categories")
        .load
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    # Its line is made up on reading, so there is no row that could hold the choice.
    def refuse_uncategorized
      return unless params[:budget_category_id] == BudgetCategory.uncategorized.id

      message = "Spending without a category has no rollover"
      render_json({ error: "uncategorized", message: message, errors: [ message ] }, status: :unprocessable_entity)
    end

    # A budget shared read-only, or not shared at all, is not found, like on the web.
    def set_budget_category
      @budget_category = BudgetCategory
        .where(budget: current_resource_owner.family.budgets)
        .find(params[:budget_category_id])
      raise ActiveRecord::RecordNotFound unless @budget_category.budget.editable_by?(current_resource_owner)
    end
end
