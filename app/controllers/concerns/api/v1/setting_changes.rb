# frozen_string_literal: true

# Reads changed settings from the body. Models cast "maybe" to true and "15th"
# to 15, so the types are checked before.
module Api::V1::SettingChanges
  extend ActiveSupport::Concern

  class InvalidSetting < StandardError; end

  included do
    wrap_parameters false

    rescue_from InvalidSetting, with: ->(error) { render_validation_error(error.message) }
    rescue_from ActiveRecord::RecordInvalid, with: :render_invalid_record
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    # Saving current_resource_owner would also save the session built for the
    # request, and count as a sign-in.
    def set_user
      @user = User.find(current_resource_owner.id)
    end

    def family
      current_resource_owner.family
    end

    def require_booleans(changes, settings)
      invalid = settings.find { |setting| changes.key?(setting) && [ true, false ].exclude?(changes[setting]) }
      raise InvalidSetting, "#{invalid} must be true or false" if invalid
    end

    def require_choice(changes, setting, choices)
      return if !changes.key?(setting) || choices.include?(changes[setting])

      raise InvalidSetting, "#{setting} is not one of the choices"
    end

    def require_text(changes, settings)
      invalid = settings.find { |setting| changes.key?(setting) && !changes[setting].is_a?(String) }
      raise InvalidSetting, "#{invalid} must be a text" if invalid
    end

    def choice_values(options)
      options.map { |_, value| value.to_s }
    end

    def render_forbidden(message, code: "forbidden")
      render_json({ error: code, message: message }, status: :forbidden)
    end

    def render_preview_features_off
      render_forbidden("Preview features are not enabled for this user", code: "feature_disabled")
    end

    def render_invalid_record(error)
      messages = error.record.errors.full_messages
      render_json({ error: "validation_failed", message: messages.to_sentence, errors: messages }, status: :unprocessable_entity)
    end
end
