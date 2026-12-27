# frozen_string_literal: true

# The order in which the user dragged the accounts of each type. It applies
# while their account order is set to manual.
class Api::V1::AccountOrdersController < Api::V1::BaseController
  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, only: :update

  # GET /api/v1/account_order
  def show
    render_order
  end

  # PATCH /api/v1/account_order
  def update
    user = current_resource_owner
    is_saved = User.transaction do
      user.update_manual_account_order(params[:account_type], params[:account_ids]) &&
        user.update!(default_account_order: "manual")
    end
    return render_validation_error(I18n.t("api.accounts.invalid_order")) unless is_saved

    render_order
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def render_order
      user = current_resource_owner
      render_json({ manual: user.account_order.manual?, account_ids: user.manual_account_order })
    end
end
