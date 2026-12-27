class RulesController < ApplicationController
  include StreamExtensions

  before_action :require_non_guest!, except: %i[index]
  before_action :set_rule, only: [  :edit, :update, :destroy, :apply, :confirm ]

  def index
    @rules = Current.family.rules.includes(:actions, conditions: :sub_conditions).ordered.to_a
    Rule.share_option_lists(@rules)
    @layout = Rule::Layout.new(Current.family, rules: @rules)
    @list_filter = Rule::ListFilter.new(@rules)

    # Fetch recent rule runs with pagination
    recent_runs_scope = RuleRun
                          .joins(:rule)
                          .where(rules: { family_id: Current.family.id })
                          .recent
                          .includes(:rule)

    @pagy, @recent_runs = pagy(recent_runs_scope, limit: safe_per_page, page_param: :runs_page)

    render layout: "settings"
  end

  def new
    @rule = Current.family.rules.build(
      resource_type: params[:resource_type].presence_in(Rule::SUPPORTED_RESOURCE_TYPES) || "transaction",
    )

    if params[:name].present?
      @rule.name = params[:name]
      @rule.conditions.build(
        condition_type: "transaction_name",
        operator: "like",
        value: params[:name]
      )
    end

    if params[:action_type].in?(Rule::Action::SUPPORTED_ACTION_TYPES) && params[:action_value].present?
      @rule.actions.build(
        action_type: params[:action_type],
        value: params[:action_value]
      )
    end
  end

  def create
    @rule = Current.family.rules.build(rule_params)

    if @rule.save_joining_group
      redirect_to confirm_rule_path(@rule, reload_on_close: true)
    else
      render_invalid_rule :new
    end
  end

  def apply
    if @rule.activate_and_apply_later
      redirect_back_or_to rules_path, notice: "#{@rule.resource_type.humanize} rule activated"
    else
      redirect_back_or_to rules_path, alert: t("rules.notification_baseline_timed_out")
    end
  end

  def confirm
    @active_rules_above_count = @rule.active_rules_above.count
    # Compute provider, model, and cost estimation for auto-categorize actions
    if @rule.auto_categorizes?
      estimate_auto_categorize(@rule.affected_resource_count)
    end
  end

  def edit
  end

  def update
    @rule.assign_attributes(rule_params)

    if @rule.save_joining_group
      flash_message = if @rule.notification_baseline_timed_out?
        { alert: t("rules.notification_baseline_timed_out") }
      else
        { notice: t(".success") }
      end

      respond_to do |format|
        format.html { redirect_back_or_to rules_path, **flash_message }
        format.turbo_stream { stream_redirect_back_or_to rules_path, **flash_message }
      end
    else
      render_invalid_rule :edit
    end
  end

  def destroy
    @rule.destroy
    redirect_to rules_path, notice: t(".success")
  end

  # Orders the top-level items: groups and rules without a group. The rules
  # inside a group are ordered by RuleGroupsController#reorder.
  def reorder
    Rule::Layout.new(Current.family).reorder!(params.require(:items))
    head :no_content
  rescue ArgumentError
    head :unprocessable_entity
  end

  def destroy_all
    Rule.destroy_all_of(Current.family)
    redirect_to rules_path, notice: t(".success")
  end

  def confirm_all
    @rules = Current.family.rules
    @total_affected_count = Rule.total_affected_resource_count(@rules)

    # Compute AI cost estimation if any rule has auto_categorize action
    if @rules.any?(&:auto_categorizes?)
      estimate_auto_categorize(@total_affected_count)
    end
  end

  def apply_all
    ApplyAllRulesJob.perform_later(Current.family)
    redirect_back_or_to rules_path, notice: t("rules.apply_all.success")
  end

  def clear_ai_cache
    ClearAiCacheJob.request_later(Current.family, user: Current.user, source: self.class.name)
    redirect_to rules_path, notice: t("rules.clear_ai_cache.success")
  end

  private
    def render_invalid_rule(template)
      # A native select cannot preserve an invalid option on resubmission. An
      # action marked for destruction is not validated, but is still rendered.
      invalid_selector = @rule.errors[:resource_type].any? ||
        @rule.actions.any? { |action| action.errors[:action_type].any? || !action.action_type.in?(Rule::Action::SUPPORTED_ACTION_TYPES) } ||
        @rule.conditions.any? { |condition| invalid_condition_selector?(condition) }

      if invalid_selector
        render plain: @rule.errors.full_messages.to_sentence, status: :unprocessable_entity
        return
      end

      render template, status: :unprocessable_entity
    end

    def invalid_condition_selector?(condition)
      condition.errors[:condition_type].any? || condition.errors[:operator].any? ||
        condition.sub_conditions.any? { |sub_condition| invalid_condition_selector?(sub_condition) }
    end

    def estimate_auto_categorize(transaction_count)
      estimate = Rule::AutoCategorizeEstimate.for(Current.family, transaction_count: transaction_count)
      @selected_model = estimate.model
      @estimated_cost = estimate.cost
    end

    def set_rule
      @rule = Current.family.rules.find(params[:id])
    end

    def rule_params
      params.require(:rule).permit(
        :resource_type, :effective_date, :active, :name, :stop_processing, :apply_immediately,
        :rule_group_id, :new_rule_group_name,
        conditions_attributes: [
          :id, :condition_type, :operator, :value, :_destroy,
          sub_conditions_attributes: [ :id, :condition_type, :operator, :value, :_destroy ]
        ],
        actions_attributes: [
          :id, :action_type, :value, :_destroy, { value: [] },
          split_rows: [ :type, :name, :share, :category_id, :merchant_id, tag_ids: [] ]
        ]
      )
    end
end
