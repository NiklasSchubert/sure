# frozen_string_literal: true

# The household's own wording of the AI prompts.
class Api::V1::AiPromptsController < Api::V1::BaseController
  include Api::V1::Administration

  SECTIONS = {
    chat_system: "main_system_prompt",
    categorizer_openai: "transaction_categorizer",
    categorizer_anthropic: "transaction_categorizer",
    merchant_openai: "merchant_detector",
    merchant_anthropic: "merchant_detector",
    insight_dig_in: "insight_dig_in"
  }.freeze

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, only: :update
  before_action :ensure_mobile_app, only: :update
  before_action :ensure_admin

  # GET /api/v1/ai_prompts
  def index
    render_json({
      max_length: Family::AiPromptable::MAX_LENGTH,
      prompts: Family::AiPromptable::KEYS.map { |key| prompt_json(key) }
    })
  end

  # PATCH /api/v1/ai_prompts/:key
  def update
    key = Family::AiPromptable::KEYS.find { |candidate| candidate.to_s == params[:key] }
    raise ActiveRecord::RecordNotFound unless key
    return render_validation_error("text is missing") unless params.key?(:text)

    require_text(params, %i[text])
    family.update!("ai_prompt_#{key}": own_text(key))
    render_json(prompt_json(key))
  end

  private

    # Kept only while it differs, so that the household gets later defaults
    def own_text(key)
      is_default = params[:text].strip == family.ai_prompt_default(key).strip
      is_default ? "" : params[:text]
    end

    def prompt_json(key)
      section = SECTIONS.fetch(key)
      provider = key.to_s[/_(openai|anthropic)\z/, 1]
      {
        key: key,
        title: t("settings.ai_prompts.show.#{section}.title"),
        subtitle: t("settings.ai_prompts.show.#{section}.subtitle"),
        provider: provider && t("settings.ai_prompts.prompt_field.provider_#{provider}"),
        text: family.ai_prompt(key) || family.ai_prompt_default(key),
        default_text: family.ai_prompt_default(key),
        custom: family.ai_prompt(key).present?,
        warning: format_warning(key, provider)
      }
    end

    def format_warning(key, provider)
      return unless family.ai_prompt_format_risk?(key)

      t("settings.ai_prompts.prompt_field.format_risk",
        provider: t("settings.ai_prompts.prompt_field.provider_#{provider}"),
        key: Family::AiPromptable::WRAPPER_KEYS.fetch(key))
    end
end
