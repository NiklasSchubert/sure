# frozen_string_literal: true

module Api::V1::AccountDetailsHelper
  # The API serves stored logos itself: storage URLs require browser auth.
  def api_account_logo_url(account)
    is_stored_logo_shown = account.logo.attached? && !(account.logo_brandfetch? && account.brandfetch_logo_url)
    return account.logo_url unless is_stored_logo_shown

    api_v1_account_logo_url(account, v: account.logo.blob.checksum)
  end

  def api_plain_decimal(number)
    number&.to_d&.to_s("F")
  end

  # The fields of the account's type, by the names in which they are submitted.
  def api_type_details(account)
    case account.accountable
    when Loan then api_loan_details(account.loan)
    when CreditCard then api_credit_card_details(account.credit_card)
    when Vehicle then api_vehicle_details(account.vehicle)
    when Property then api_property_details(account.property)
    when Crypto then { tax_treatment: account.crypto.tax_treatment }
    else {}
    end
  end

  # The settings of the provider that decide how a card's balance is read, by
  # what the web's form offers for it.
  def api_card_settings(account)
    credit = account.provider_account_for("EnableBankingAccount") || account.provider_account_for("LunchflowAccount")
    sign = account.provider_account_for("SimplefinAccount") || account.provider_account_for("SophtronAccount")
    {
      treat_balance_as_available_credit: credit&.treat_balance_as_available_credit?,
      has_balance_sign: sign.present?,
      balance_sign_override: sign&.balance_sign_override
    }
  end

  private

    def api_loan_details(loan)
      {
        initial_balance: api_plain_decimal(loan.initial_balance),
        interest_rate: api_plain_decimal(loan.interest_rate),
        rate_type: loan.rate_type,
        down_payment: api_plain_decimal(loan.down_payment),
        start_date: loan.start_date,
        term_months: loan.term_months,
        day_count_convention: loan.day_count_convention,
        insurance_rate: api_plain_decimal(loan.insurance_rate),
        insurance_rate_type: loan.insurance_rate_type,
        principal_only_transfers: loan.principal_only_transfers,
        rate_changes: loan.rate_change_rows,
        rate_schedule_snapshot: loan.rate_schedule_snapshot
      }
    end

    def api_credit_card_details(card)
      {
        available_credit: api_plain_decimal(card.available_credit),
        minimum_payment: api_plain_decimal(card.minimum_payment),
        apr: api_plain_decimal(card.apr),
        annual_fee: api_plain_decimal(card.annual_fee),
        expiration_date: card.expiration_date,
        statement_close_day: card.statement_close_day,
        due_day: card.due_day
      }
    end

    def api_vehicle_details(vehicle)
      is_linked = vehicle.account.linked?
      {
        make: vehicle.make,
        model: vehicle.model,
        year: vehicle.year,
        mileage_value: vehicle.mileage_value,
        mileage_unit: vehicle.mileage_unit,
        initial_balance: (api_plain_decimal(vehicle.purchase_price.amount) unless is_linked),
        purchase_date: (vehicle.account.opening_anchor_date unless is_linked)
      }
    end

    def api_property_details(property)
      {
        year_built: property.year_built,
        area_value: property.area_value,
        area_unit: property.area_unit,
        cost_tag_id: property.cost_tag_id,
        address: Api::V1::AccountAttributes::ADDRESS_ATTRIBUTES.index_with { |name| property.address&.public_send(name) },
        purchase_date: (Property::PurchaseValue.new(property.account).default_date if property.account.draft?)
      }
    end
end
