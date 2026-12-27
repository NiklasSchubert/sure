# frozen_string_literal: true

# The family's category lock, which stops new categories.
class Api::V1::CategoryLocksController < Api::V1::BaseController
  before_action :ensure_read_scope, only: :show
  before_action -> { authorize_scope!(:write) }, only: :update
  before_action :ensure_admin, only: :update

  # GET /api/v1/categories/lock
  def show
    render_lock
  end

  # PATCH /api/v1/categories/lock
  def update
    locked = params[:locked]
    return render_validation_error("locked must be true or false") unless [ true, false ].include?(locked)

    family.update!(categories_locked: locked)
    render_lock
  end

  private

    def family
      current_resource_owner.family
    end

    def ensure_admin
      return if current_resource_owner.admin?

      render_json({ error: "forbidden", message: t("shared.require_admin") }, status: :forbidden)
    end

    def render_lock
      render_json({
        locked: family.categories_locked?,
        can_change: current_resource_owner.admin?,
        can_edit: !current_resource_owner.guest?
      })
    end
end
