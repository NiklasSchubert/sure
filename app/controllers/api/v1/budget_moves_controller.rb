# frozen_string_literal: true

# Moves budgeted money between two categories of a budget, as the web's "Move money" does.
class Api::V1::BudgetMovesController < Api::V1::BaseController
  # What a budget's decimal(19,4) columns hold.
  MAX_DECIMALS = 4
  MAX_INTEGER_DIGITS = 15

  before_action :ensure_write_scope
  before_action :set_budget

  # POST /api/v1/budgets/:budget_id/moves
  def create
    from_id, to_id, raw_amount = move_params.require(%i[from_id to_id amount])
    amount = parse_amount(raw_amount)
    return render_validation_error("amount must be a number with at most #{MAX_DECIMALS} decimals") if amount.nil?

    from = @budget.budget_categories.find(from_id)
    to = @budget.budget_categories.find(to_id)

    BudgetCategory.move_allocation!(from: from, to: to, amount: amount)
    # Only after the move has committed: the calculator takes an advisory lock,
    # and taking it while holding the move's row locks can deadlock two moves.
    Budget::RolloverCalculator.new(family: @budget.family, user: @budget.user).recompute!

    @budget = editable_budget
    @budget_categories = lines_sharing_a_total_with(from, to)
    render :create
  rescue BudgetCategory::InvalidMove => e
    render_json({ error: e.reason, message: e.message, errors: [ e.message ] }, status: :unprocessable_entity)
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_budget
      @budget = editable_budget
    end

    # A budget shared read-only, or not shared at all, is not found, like on the web.
    def editable_budget
      budget = current_resource_owner.family.budgets.find(params[:budget_id])
      raise ActiveRecord::RecordNotFound unless budget.editable_by?(current_resource_owner)

      budget
    end

    def move_params
      params.require(:budget_move).permit(:from_id, :to_id, :amount)
    end

    # nil for what would be rounded on saving, or is absurdly large
    def parse_amount(raw)
      amount = parse_decimal(raw)
      amount if amount && amount.exponent <= MAX_INTEGER_DIGITS && amount.scale <= MAX_DECIMALS
    end

    # A move also changes the parent's total and what subcategories without a
    # budget of their own have left.
    def lines_sharing_a_total_with(*moved)
      top_level_ids = moved.map { |line| top_level_category_id(line) }
      @budget.budget_categories.select { |line| top_level_ids.include?(top_level_category_id(line)) }
    end

    def top_level_category_id(budget_category)
      budget_category.category.parent_id || budget_category.category_id
    end
end
