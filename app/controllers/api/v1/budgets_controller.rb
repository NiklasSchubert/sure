# frozen_string_literal: true

class Api::V1::BudgetsController < Api::V1::BaseController
  include Pagy::Backend
  include Api::V1::BudgetAmountParam

  before_action :ensure_read_scope, only: %i[index show]
  before_action :ensure_write_scope, only: :update
  before_action :set_budget, only: %i[show update]
  before_action :ensure_budget_editable, only: :update

  def index
    budgets_query = apply_filters(budgets_scope).order(start_date: :desc)
    @per_page = safe_per_page_param

    @pagy, @budgets = pagy(
      budgets_query,
      page: safe_page_param,
      limit: @per_page
    )

    render :index
  end

  def show
    render :show
  end

  def update
    amounts = budget_update_params.transform_values { |raw| parse_budget_amount(raw) }
    return render_validation_error("Provide budgeted_spending or expected_income") if amounts.empty?

    invalid = amounts.select { |_attribute, amount| amount.nil? }.keys
    return render_validation_error("#{invalid.join(', ')} must be a number of at least 0") if invalid.any?

    @budget.update!(amounts)
    render :show
  end

  private

    def set_budget
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      @budget = budgets_scope.find(params[:id])
    end

    def ensure_read_scope
      authorize_scope!(:read)
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    # A budget shared read-only, or not shared at all, is not found, like on the web.
    def ensure_budget_editable
      raise ActiveRecord::RecordNotFound unless @budget.editable_by?(current_resource_owner)
    end

    def budget_update_params
      params.require(:budget).permit(:budgeted_spending, :expected_income).to_h.symbolize_keys
    end

    def apply_filters(query)
      query = query.where("budgets.start_date >= ?", parse_date_param(:start_date)) if params[:start_date].present?
      query = query.where("budgets.end_date <= ?", parse_date_param(:end_date)) if params[:end_date].present?
      query
    end

    def budgets_scope
      current_resource_owner.family.budgets
        .where(user_id: visible_owner_ids)
        .includes(:user, budget_categories: :category)
    end

    # nil (the shared household budget) + the caller's own personal budget +
    # any owner who granted the caller a BudgetShare (read-only or
    # read-write; writes are checked separately).
    def visible_owner_ids
      shared_with_me = BudgetShare.where(viewer_id: current_resource_owner.id).pluck(:owner_id)
      [ nil, current_resource_owner.id, *shared_with_me ]
    end
end
