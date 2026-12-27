# frozen_string_literal: true

# Creates, changes and deletes transaction rules by the web's rules.
class Api::V1::RuleChangesController < Api::V1::BaseController
  include Api::V1::RuleEditing
  include Api::V1::RuleDefinitionParams

  before_action :ensure_write_scope
  before_action :reject_guest_writes!
  before_action :set_rule, only: %i[update destroy]

  # POST /api/v1/rules
  def create
    @rule = family.rules.new(resource_type: "transaction")
    editor = Rule::Editor.new(@rule)
    assign_definition(editor, rule_definition)
    render_saved(editor.save, status: :created)
  end

  # PATCH /api/v1/rules/:id
  def update
    is_saved = refusing_unknown_parts do
      Rule::Editor.new(@rule).update(rule_definition, definition_version: definition_version)
    end
    render_saved(is_saved, status: :ok)
  rescue Rule::Editor::OutdatedError
    message = "The rule changed meanwhile. Load it again."
    render_json({ error: "rule_changed", message: message, errors: [ message ] }, status: :conflict)
  end

  # DELETE /api/v1/rules/:id
  def destroy
    @rule.destroy!
    head :no_content
  end

  # DELETE /api/v1/rules/destroy_all
  def destroy_all
    Rule.destroy_all_of(family)
    head :no_content
  end

  private

    def render_saved(is_saved, status:)
      return render_unprocessable(*@rule.errors.full_messages) unless is_saved

      @notification_baseline_timed_out = @rule.notification_baseline_timed_out?
      @rule = find_rule(@rule.id)
      render :show, status: status
    end
end
