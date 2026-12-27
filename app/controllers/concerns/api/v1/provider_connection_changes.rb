# frozen_string_literal: true

module Api::V1::ProviderConnectionChanges
  extend ActiveSupport::Concern

  include Api::V1::SettingChanges

  included do
    before_action :ensure_write_scope
    before_action :set_control
  end

  private

    def set_control
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:provider_connection_id])

      @control = ProviderConnectionControl.find(
        family, type: params[:provider_type], id: params[:provider_connection_id], user: current_resource_owner
      )
      raise ActiveRecord::RecordNotFound if @control.item.try(:scheduled_for_deletion?)

      render_forbidden("Only an admin can change this connection") unless @control.manageable?
    end
end
