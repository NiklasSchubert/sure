# frozen_string_literal: true

# Previews and runs rules. As on the web, a run also changes what was set by hand,
# and running one rule switches it on.
class Api::V1::RuleApplicationsController < Api::V1::BaseController
  include Api::V1::RuleEditing
  include Api::V1::RuleDefinitionParams

  SAMPLE_SIZE = 25

  before_action :ensure_read_scope, only: %i[preview confirm confirm_all]
  before_action :ensure_write_scope, only: %i[apply apply_all clear_ai_cache]
  before_action :reject_guest_writes!
  before_action :set_rule, only: %i[confirm apply]

  # POST /api/v1/rules/preview
  # POST /api/v1/rules/:id/preview
  #
  # What the rule would match with these changes, which are not saved.
  def preview
    rule = params[:id] ? find_rule(params[:id]) : family.rules.new(resource_type: "transaction")
    editor = Rule::Editor.new(rule)
    assign_definition(editor, rule_definition)
    previewed_rule = editor.unsaved_copy
    return render_unprocessable(*rule.errors.full_messages) unless previewed_rule

    load_preview(previewed_rule)
  end

  # GET /api/v1/rules/:id/confirm
  def confirm
    load_preview(@rule)
    @active_rules_above_count = @rule.active_rules_above.count
    @estimate = estimate(@match_count || 0) if @rule.auto_categorizes?
  end

  # POST /api/v1/rules/:id/apply
  def apply
    if @rule.activate_and_apply_later
      render_queued
    else
      render_unprocessable(t("rules.notification_baseline_timed_out"), code: "notification_baseline_timed_out")
    end
  rescue ActiveRecord::RecordInvalid => e
    render_unprocessable(*e.record.errors.full_messages)
  end

  # GET /api/v1/rules/confirm_all
  def confirm_all
    @rules = family.rules.includes(:actions, conditions: :sub_conditions).to_a
    @match_count = Rule.total_affected_resource_count(@rules)
    @estimate = estimate(@match_count) if @rules.any?(&:auto_categorizes?)
  end

  # POST /api/v1/rules/apply_all
  def apply_all
    ApplyAllRulesJob.perform_later(family)
    render_queued
  end

  # POST /api/v1/rules/clear_ai_cache
  def clear_ai_cache
    ClearAiCacheJob.request_later(family, user: current_resource_owner, source: self.class.name, origin: "the API")
    render_queued
  end

  private

    # The count stays nil when a pattern took too long to check.
    def load_preview(rule)
      preview = Rule::Preview.new(rule, user: current_resource_owner, sample_size: SAMPLE_SIZE)
      @sample = preview.sample
      @visible_match_count = preview.visible_match_count
      @match_count = preview.match_count
    rescue Rule::SafeRegex::TimeoutError
      @sample = []
      @visible_match_count = nil
      @match_count = nil
    end

    def estimate(transaction_count)
      Rule::AutoCategorizeEstimate.for(family, transaction_count: transaction_count)
    end

    def render_queued
      render_json({ message: "Queued" }, status: :accepted)
    end
end
