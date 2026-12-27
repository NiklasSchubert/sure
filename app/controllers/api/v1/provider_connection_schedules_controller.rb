# frozen_string_literal: true

class Api::V1::ProviderConnectionSchedulesController < Api::V1::BaseController
  include Api::V1::ProviderConnectionChanges

  # PATCH /api/v1/provider_connections/:provider_connection_id/sync_schedule
  def update
    return render_validation_error("interval_minutes is missing") unless params.key?(:interval_minutes)
    return render_validation_error("This connection takes no schedule") unless @control.can_schedule?

    require_choice(params, :interval_minutes, [ nil, *SyncSchedule::INTERVALS ])
    interval_minutes = params[:interval_minutes]
    return clear_schedule if interval_minutes.nil?

    schedule = SyncSchedule.assign(@control.item, interval_minutes)
    raise ActiveRecord::RecordInvalid, schedule if schedule.errors.any?

    render_json({ sync_interval_minutes: schedule.interval_minutes, next_sync_at: schedule.next_run_at })
  end

  private

    def clear_schedule
      @control.item.sync_schedule&.destroy!
      render_json({ sync_interval_minutes: nil, next_sync_at: nil })
    end
end
