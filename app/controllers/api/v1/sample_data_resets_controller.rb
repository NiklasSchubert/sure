# frozen_string_literal: true

# Like DELETE /api/v1/users/reset, but fills the household with sample data.
class Api::V1::SampleDataResetsController < Api::V1::BaseController
  include Api::V1::SettingChanges

  before_action :ensure_write_scope

  # POST /api/v1/users/reset/sample_data
  def create
    user = current_resource_owner
    return render_forbidden("Only an admin can reset the household") unless user.admin?

    FamilyResetJob.perform_later(family, load_sample_data_for_email: user.email)
    render_json({ message: "Reset with sample data has been initiated", status: "queued" }, status: :accepted)
  end
end
