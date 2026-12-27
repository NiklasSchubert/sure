# frozen_string_literal: true

class Api::V1::SyncCancellationsController < Api::V1::BaseController
  include Api::V1::SettingChanges

  before_action :ensure_write_scope

  # POST /api/v1/syncs/:id/cancel
  def create
    raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

    sync = Sync.for_family(family, resource_owner: current_resource_owner).find(params[:id])
    raise ActiveRecord::RecordNotFound unless sync.cancellable_by?(current_resource_owner)

    if sync.request_cancel!
      head :accepted
    else
      render_json({ error: "already_finished", message: t("syncs.cancel.not_cancellable") }, status: :conflict)
    end
  end
end
