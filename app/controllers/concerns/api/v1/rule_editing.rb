# frozen_string_literal: true

# What the endpoints that change, preview and run rules share. As on the web,
# guests can only look at the list.
module Api::V1::RuleEditing
  extend ActiveSupport::Concern

  private

    def family
      current_resource_owner.family
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def find_rule(id)
      raise ActiveRecord::RecordNotFound, "Rule not found" unless valid_uuid?(id)

      family.rules.includes(:actions, conditions: :sub_conditions).find(id)
    end

    def set_rule
      @rule = find_rule(params[:id])
    end

    def render_unprocessable(*messages, code: "unprocessable_entity")
      render_json({ error: code, message: messages.join(", "), errors: messages }, status: :unprocessable_entity)
    end

    def render_layout_changed
      render_unprocessable("The rules changed meanwhile. Load them again.", code: "layout_changed")
    end
end
