# frozen_string_literal: true

# Who sees the members of the household and who manages them, as on the web's
# profile page.
module Api::V1::HouseholdAccess
  extend ActiveSupport::Concern

  private

    def ensure_household_shown
      render_forbidden("Guests cannot see the members of the household") if current_resource_owner.ui_layout_intro?
    end

    def ensure_household_admin
      render_forbidden("Only an admin can manage the members of the household") unless current_resource_owner.admin?
    end
end
