# frozen_string_literal: true

class Api::V1::ProviderConnectionSyncsController < Api::V1::BaseController
  include Api::V1::ProviderConnectionChanges

  # POST /api/v1/provider_connections/:provider_connection_id/sync
  def create
    unless @control.can_sync?
      return render_json({ error: "browser_required", message: "This connection can only sync from the web page" }, status: :conflict)
    end

    @control.item.sync_on_request
    head :accepted
  end
end
