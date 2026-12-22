# frozen_string_literal: true

# Sets up a month's budget from the last one, as the web's "Copy from" button does.
class Api::V1::BudgetCopiesController < Api::V1::BaseController
  MONTH_FORMAT = /\A\d{4}-(0[1-9]|1[0-2])\z/
  HOUSEHOLD = "household"

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, only: :create
  before_action :set_date

  # GET /api/v1/budget_copies?month=2026-12
  def index
    @personal_budgets = current_resource_owner.family.personal_budgets?
    @month_copies = Budget::MonthCopy.available_for(current_resource_owner, date: @date)
  end

  # POST /api/v1/budget_copies
  def create
    month_copy = Budget::MonthCopy.new(viewer: current_resource_owner, owner: requested_owner, date: @date)
    raise ActiveRecord::RecordNotFound unless month_copy.editable?
    return render_refusal("month_out_of_range", "Budgets cannot be set up for this month") unless month_copy.in_range?

    @budget = month_copy.copy!
    render :create, status: :created
  rescue Budget::MonthCopy::Refused => e
    render_refusal(e.reason, e.message)
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def copy_params
      params.require(:budget_copy).permit(:month, :owner)
    end

    # The first day of the budget period that starts in the given month.
    def set_date
      month = action_name == "create" ? copy_params.require(:month) : params.require(:month)
      return render_validation_error("month must be given as YYYY-MM") unless MONTH_FORMAT.match?(month.to_s)

      first_of_month = Date.strptime(month, "%Y-%m")
      @date = Budget.param_to_date(Budget.date_to_param(first_of_month), family: current_resource_owner.family)
    end

    # nil is the household budget
    def requested_owner
      owner = copy_params.require(:owner)
      return if owner == HOUSEHOLD

      current_resource_owner.family.users.find(owner)
    end

    def render_refusal(code, message)
      render_json({ error: code, message: message, errors: [ message ] }, status: :unprocessable_entity)
    end
end
