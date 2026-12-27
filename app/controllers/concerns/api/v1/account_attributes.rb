# frozen_string_literal: true

# Reads the submitted account in the shape the forms' models take.
module Api::V1::AccountAttributes
  extend ActiveSupport::Concern

  BASE_ATTRIBUTES = %i[name institution_name institution_domain notes exclude_from_reports].freeze
  ADDRESS_ATTRIBUTES = %i[line1 line2 locality region country postal_code].freeze
  TYPE_DETAILS = {
    "Loan" => [
      :rate_type, :interest_rate, :term_months, :initial_balance, :start_date, :down_payment, :insurance_rate,
      :insurance_rate_type, :day_count_convention, :principal_only_transfers, :rate_schedule_snapshot,
      { rate_changes: %i[effective_date rate] }
    ],
    "CreditCard" => %i[
      available_credit minimum_payment apr annual_fee expiration_date statement_close_day due_day
    ],
    "Vehicle" => %i[
      make model year mileage_value mileage_unit initial_balance initial_balance_shown purchase_date
    ],
    "Property" => [ :year_built, :area_value, :area_unit, :cost_tag_id, { address: ADDRESS_ATTRIBUTES } ],
    "Crypto" => %i[tax_treatment]
  }.freeze

  private

    def submitted
      @submitted ||= params.require(:account)
    end

    def account_attributes(accountable_class)
      submitted.permit(*BASE_ATTRIBUTES).to_h.merge(
        accountable_attributes: type_attributes(accountable_class)
      )
    end

    def type_attributes(accountable_class)
      permitted = params.permit(account: { type_details: TYPE_DETAILS.fetch(accountable_class.name, []) })
      details = permitted.dig(:account, :type_details).to_h
      details[:address_attributes] = details.delete(:address) if details.key?(:address)
      details[:subtype] = submitted[:subtype].presence if submitted.key?(:subtype)
      details
    end

    def submitted_balance
      parse_decimal(submitted[:balance]) if submitted[:balance].present?
    end

    # What the models would raise on, or silently read as zero or nothing
    def problem_with_account(accountable_class, current_subtype: nil)
      problem_with_balance || problem_with_currency ||
        problem_with_subtype(accountable_class, current_subtype) || problem_with_details(accountable_class)
    end

    def problem_with_balance
      return if submitted[:balance].blank?

      I18n.t("api.accounts.invalid_amount") unless submitted_balance
    end

    def problem_with_currency
      return if submitted[:currency].blank?

      is_known = Money::Currency.all.key?(submitted[:currency].to_s.downcase)
      I18n.t("api.accounts.invalid_currency") unless is_known
    end

    def problem_with_subtype(accountable_class, current_subtype)
      subtype = submitted[:subtype]
      return if subtype.blank? || subtype == current_subtype

      I18n.t("api.accounts.invalid_subtype") unless accountable_class::SUBTYPES.key?(subtype)
    end

    def problem_with_details(accountable_class)
      details = type_attributes(accountable_class)
      invalid_name = details.find do |name, submitted_text|
        submitted_text.present? && !readable?(accountable_class.type_for_attribute(name).type, submitted_text)
      end&.first
      invalid_name ||= :tax_treatment unless known_tax_treatment?(details[:tax_treatment])
      return unless invalid_name

      I18n.t("api.accounts.invalid_detail", name: accountable_class.human_attribute_name(invalid_name))
    end

    # Any other raises on assignment
    def known_tax_treatment?(tax_treatment)
      tax_treatment.nil? || Crypto.tax_treatments.key?(tax_treatment)
    end

    def readable?(type, text)
      case type
      when :decimal then parse_decimal(text).present?
      when :integer then text.to_s.match?(/\A-?\d+\z/)
      when :date then parse_date(text).present?
      else true
      end
    end
end
