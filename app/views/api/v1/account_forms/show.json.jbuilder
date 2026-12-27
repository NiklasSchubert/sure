# frozen_string_literal: true

choices = ->(options) { options.map { |label, value| { value: value, label: label } } }
labels = ->(scope, values) { values.map { |value| { value: value, label: t("#{scope}.#{value}") } } }

json.default_currency @family.currency
json.default_opening_balance_date Time.zone.today - 2.years
json.earliest_date Entry.min_supported_date + 1
json.currencies @family.enabled_currency_objects do |currency|
  json.code currency.iso_code
  json.name currency.name
end

json.account_types Accountable::TYPES do |type|
  accountable_class = type.constantize
  json.account_type type.underscore
  json.label accountable_class.singular_display_name
  json.classification accountable_class.classification
  if accountable_class == Investment
    json.subtype_groups Investment.subtypes_grouped_for_select(currency: @family.currency) do |group, options|
      json.label group
      json.subtypes choices.call(options)
    end
  else
    # A credit card's form has no choice, as there is only one
    options = accountable_class == CreditCard ? [] : accountable_class.subtype_options_for_select
    json.subtype_groups(options.empty? ? [] : [ { label: nil, subtypes: choices.call(options) } ])
  end
end

json.rate_types choices.call(loan_rate_type_options(Loan.new))
json.day_count_conventions choices.call(loan_day_count_convention_options)
json.insurance_rate_types choices.call(loan_insurance_rate_type_options)
json.tax_treatments labels.call("accounts.tax_treatments", Crypto.tax_treatments.keys)
json.cost_basis_methods labels.call("accounts.form.cost_basis_methods", Account.cost_basis_methods.keys)
json.area_units choices.call([
  [ t("properties.overview_fields.square_feet"), "sqft" ], [ t("properties.overview_fields.square_meters"), "sqm" ]
])
json.mileage_units choices.call([
  [ t("vehicles.form.mileage_unit_miles"), "mi" ], [ t("vehicles.form.mileage_unit_kilometers"), "km" ]
])
json.max_term_months Loan::Simulator::MAX_PERIODS
json.tags @family.tags.alphabetically do |tag|
  json.id tag.id
  json.name tag.name
end
