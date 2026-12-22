# frozen_string_literal: true

# The API's counterpart to RecurringFeatureGuardable: bills are a preview
# feature, and a family can switch recurring transactions off.
module Api::V1::RecurringFeatureGuard
  extend ActiveSupport::Concern

  private
    def ensure_recurring_enabled
      unless current_resource_owner.preview_features_enabled?
        return render_json({ error: "feature_disabled", message: "Preview features are not enabled for this user" }, status: :forbidden)
      end
      return unless current_resource_owner.family.recurring_transactions_disabled?

      render_json({ error: "recurring_disabled", message: "Recurring transactions are switched off for this family" }, status: :forbidden)
    end
end
