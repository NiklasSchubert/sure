# frozen_string_literal: true

# The switches of the classifier and the merchant matcher. Each is on while
# the household has an active rule for it.
class Api::V1::ClassifierRulesController < Api::V1::BaseController
  include Api::V1::Administration

  TEXTS = { "bayes_categorize" => "classifier", "fill_similar_merchants" => "matcher" }.freeze

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, only: :update
  before_action :ensure_admin

  # GET /api/v1/classifier_rules
  def index
    render_json({ classifier_rules: TEXTS.keys.map { |action_type| rule_json(action_type) } })
  end

  # PATCH /api/v1/classifier_rules/:id
  def update
    action_type = params[:id].presence_in(TEXTS.keys)
    raise ActiveRecord::RecordNotFound unless action_type
    return render_validation_error("active is missing") unless params.key?(:active)

    require_booleans(params, %i[active add_missing_rule])
    is_missing = params[:active] && !family.classifier_rules(action_type).exists?
    return render_missing_rule(action_type) if is_missing && !params[:add_missing_rule]

    if is_missing
      family.add_classifier_rule!(action_type)
    else
      family.set_classifier_rule_active!(action_type, params[:active])
    end
    render_json(rule_json(action_type))
  end

  private

    def render_missing_rule(action_type)
      message = t("settings.classifiers.show.add_rule_body", name: Family.classifier_rule_name(action_type))
      render_json({ error: "rule_missing", message: message }, status: :conflict)
    end

    def rule_json(action_type)
      section = TEXTS.fetch(action_type)
      {
        id: action_type,
        name: Family.classifier_rule_name(action_type),
        label: t("settings.classifiers.#{section}.rule"),
        hint: t("settings.classifiers.#{section}.rule_hint"),
        active: family.classifier_rule_active?(action_type),
        exists: family.classifier_rules(action_type).exists?
      }
    end
end
