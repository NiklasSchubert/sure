# frozen_string_literal: true

# What the web's forms offer for the user's and the household's settings. Labels
# follow the `locale` parameter.
class Api::V1::SettingChoicesController < Api::V1::BaseController
  before_action :ensure_read_scope

  # GET /api/v1/setting_choices
  def show
    timezone = current_resource_owner.family.timezone
    render_json({
      languages: choices(helpers.language_options),
      timezones: choices(helpers.timezone_options(timezone)),
      countries: choices(helpers.country_options),
      date_formats: choices(Family::DATE_FORMATS),
      currencies: Money::Currency.as_options.map { |currency| { value: currency.iso_code, label: currency.name } },
      account_orders: AccountOrder.all.map { |order| { value: order.key, label: order.label } }
    })
  end

  private

    def choices(options)
      options.map { |label, value| { value: value.to_s, label: label } }
    end
end
