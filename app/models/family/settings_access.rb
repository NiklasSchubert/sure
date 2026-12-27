# Which household settings which member may change.
module Family::SettingsAccess
  extend ActiveSupport::Concern

  MEMBER_SETTINGS = %i[name currency country date_format timezone locale month_start_day].freeze
  ADMIN_SETTINGS = %i[
    moniker default_account_sharing enabled_currencies personal_budgets household_budget_enabled
    investment_contributions_as_spending manual_reconciliation
  ].freeze

  PREVIEW_SETTINGS = %i[personal_budgets household_budget_enabled manual_reconciliation].freeze

  # Forms send these two along unchanged
  SETTINGS_COMPARED = %i[moniker default_account_sharing].freeze
  private_constant :SETTINGS_COMPARED

  # The web's form locks the name for everyone but admins, although the server
  # takes it from them.
  def settings_changeable_by(user)
    return MEMBER_SETTINGS.without(:name) unless user.admin?

    settings = [ *MEMBER_SETTINGS, *ADMIN_SETTINGS, :auto_generate_transaction_names ]
    user.preview_features_enabled? ? settings : settings - PREVIEW_SETTINGS
  end

  def admin_settings_change?(attributes)
    ADMIN_SETTINGS.any? do |setting|
      next attributes.key?(setting) unless setting.in?(SETTINGS_COMPARED)

      attributes[setting].present? && attributes[setting] != public_send(setting)
    end
  end
end
