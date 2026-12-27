class CreditCardsController < ApplicationController
  include AccountableResource

  permitted_accountable_attributes(
    :id,
    :available_credit,
    :minimum_payment,
    :apr,
    :annual_fee,
    :expiration_date,
    :statement_close_day,
    :due_day
  )

  def update
    # Read before the update, to notice a changed limit after it.
    provider_settings = CreditCard::ProviderSettings.new(@account)
    super
    # Only apply provider settings once the account update succeeded; a failed
    # update renders :edit and must not persist the flag.
    return unless account_updated?
    return if provider_settings.update(submitted_provider_settings)

    flash.delete(:notice)
    flash[:alert] = t("credit_cards.update.sophtron_balance_sign_error")
  end

  private
    def submitted_provider_settings
      permitted = params.permit(account: {
        enable_banking: [ :treat_balance_as_available_credit ],
        lunchflow: [ :treat_balance_as_available_credit ],
        simplefin: [ :balance_sign_override ],
        sophtron: [ :balance_sign_override ]
      })
      permitted.fetch(:account, {}).to_h.deep_symbolize_keys
    end
end
