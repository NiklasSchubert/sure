# frozen_string_literal: true

# What the household's AI calls used and cost, in US dollars.
class Api::V1::AiUsagesController < Api::V1::BaseController
  include Api::V1::Administration

  DEFAULT_DAYS = 30
  MAX_DAYS = 3650
  MAX_CALLS = 100

  before_action :ensure_read_scope
  before_action :ensure_admin

  # GET /api/v1/ai_usage
  def show
    end_date = date_param(:end_date) || Date.current
    start_date = date_param(:start_date) || end_date - days_param
    return render_validation_error("start_date must not be after end_date") if start_date > end_date

    period = start_date.beginning_of_day..end_date.end_of_day
    calls = family.llm_usages.for_date_range(period.begin, period.end).recent_calls(limit: MAX_CALLS)
    render_json({
      start_date: start_date,
      end_date: end_date,
      prices_checked_on: LlmUsage::PRICING_VERIFIED_ON,
      **statistics(period),
      calls: calls.map { |call| call_json(call) }
    })
  end

  private

    def date_param(name)
      return if params[name].blank?

      parse_date(params[name]) || raise(InvalidSetting, "#{name} must be a date like 2026-01-31")
    end

    def days_param
      return DEFAULT_DAYS if params[:days].blank?

      days = Integer(params[:days].to_s, 10, exception: false)
      return days if days&.between?(1, MAX_DAYS)

      raise InvalidSetting, "days must be a number from 1 to #{MAX_DAYS}"
    end

    def statistics(period)
      statistics = LlmUsage.statistics_for_family(family, start_date: period.begin, end_date: period.end)
      {
        **statistics.except(:by_operation, :by_model),
        by_operation: statistics[:by_operation].map { |operation, cost| { name: operation.humanize, cost: cost } },
        by_model: statistics[:by_model].map { |model, cost| { name: model, cost: cost } }
      }
    end

    def call_json(call)
      {
        id: call.id,
        created_at: call.created_at,
        operation: call.operation.humanize,
        model: call.model,
        status: call.status,
        requests_count: call.requests_count,
        prompt_tokens: call.prompt_tokens,
        completion_tokens: call.completion_tokens,
        estimated_cost: call.estimated_cost&.to_f
      }
    end
end
