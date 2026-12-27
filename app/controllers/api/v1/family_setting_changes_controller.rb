# frozen_string_literal: true

# Changes household settings. Who may change what is the same as on the web,
# where some of them are part of the preview features.
class Api::V1::FamilySettingChangesController < Api::V1::BaseController
  include Api::V1::SettingChanges

  SWITCHES = %i[
    personal_budgets household_budget_enabled investment_contributions_as_spending
    manual_reconciliation auto_generate_transaction_names
  ].freeze

  before_action :ensure_write_scope

  # PATCH /api/v1/family_settings
  def update
    @family = family
    user = current_resource_owner
    needs_admin = @family.admin_settings_change?(submitted) || submitted.key?(:auto_generate_transaction_names)
    return render_forbidden("Only an admin can change this setting") if needs_admin && !user.admin?

    needs_preview = Family::PREVIEW_SETTINGS.any? { |setting| submitted.key?(setting) }
    return render_preview_features_off if needs_preview && !user.preview_features_enabled?

    @family.update!(setting_changes)
    render "api/v1/family_settings/show"
  end

  private

    def submitted
      @submitted ||= params.expect(family: [
        *Family::MEMBER_SETTINGS,
        *Family::ADMIN_SETTINGS.without(:enabled_currencies),
        :auto_generate_transaction_names,
        { enabled_currencies: [] }
      ])
    end

    def setting_changes
      require_text(submitted, %i[name])
      require_booleans(submitted, SWITCHES)
      require_choice(submitted, :month_start_day, [ *1..28 ])
      require_choice(submitted, :moniker, Family::MONIKERS)
      require_choice(submitted, :default_account_sharing, Family::SHARING_DEFAULTS)
      require_choice(submitted, :currency, currency_codes)
      require_choice(submitted, :date_format, choice_values(Family::DATE_FORMATS))
      require_choice(submitted, :country, choice_values(helpers.country_options))
      require_choice(submitted, :timezone, choice_values(helpers.timezone_options(family.timezone)))
      require_choice(submitted, :locale, choice_values(helpers.language_options))
      require_known_currencies
      submitted
    end

    # The model would skip unknown ones and take an empty list for all of them
    def require_known_currencies
      return unless submitted.key?(:enabled_currencies)

      codes = submitted[:enabled_currencies]
      is_valid = codes.present? && (codes - currency_codes).empty?
      raise InvalidSetting, "enabled_currencies must list known currency codes" unless is_valid
    end

    def currency_codes
      Money::Currency.as_options.map(&:iso_code)
    end
end
