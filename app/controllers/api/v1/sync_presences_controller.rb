# frozen_string_literal: true

# Clients report here that their user is in the app, and get a bank sync that
# is fetched on the user's behalf when the last one is old enough.
class Api::V1::SyncPresencesController < Api::V1::BaseController
  before_action :ensure_write_scope

  # POST /api/v1/sync/presence
  def create
    presence_sync = EnableBankingItem::PresenceSync.new(
      current_resource_owner.family,
      presence: EnableBankingItem::PsuPresence.new(ip: request.remote_ip, user_agent: request.user_agent),
      forced: ActiveModel::Type::Boolean.new.cast(params[:force])
    )

    unavailable_reason = presence_sync.unavailable_reason
    return render_json({ status: "unavailable", reason: unavailable_reason }) if unavailable_reason
    return render_fresh(presence_sync) if presence_sync.fresh?

    sync = presence_sync.start
    render_json({
      status: "started",
      sync_id: sync.id,
      retry_after_seconds: presence_sync.retry_after.to_i
    }, status: :accepted)
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def render_fresh(presence_sync)
      render_json({
        status: "fresh",
        last_sync_age_seconds: presence_sync.last_sync_age.to_i,
        retry_after_seconds: presence_sync.retry_after.to_f.ceil
      })
    end
end
