# How the providers of a linked credit card read its balance.
class CreditCard::ProviderSettings
  BALANCE_SIGN_OVERRIDES = %w[credit debt].freeze

  attr_reader :account

  # The account update that comes in between saves more than once (locks),
  # which clears saved_changes, so the limit is compared before and after.
  def initialize(account)
    @account = account
    @available_credit_before = account.accountable&.available_credit
  end

  # +settings+ holds the submitted settings by provider; those left out stay.
  # Returns false when Sophtron's could not be applied.
  def update(settings)
    update_enable_banking(settings[:enable_banking])
    update_lunchflow(settings[:lunchflow])
    update_simplefin(settings[:simplefin])
    update_sophtron(settings[:sophtron])
  end

  private
    def update_enable_banking(settings)
      return if settings.blank?

      update_setting(
        provider_type: "EnableBankingAccount",
        attribute: :treat_balance_as_available_credit,
        value: ActiveModel::Type::Boolean.new.cast(settings[:treat_balance_as_available_credit])
      ) do |provider_account|
        # Re-sync so the balance is reinterpreted right away instead of on the next scheduled sync
        provider_account.enable_banking_item.sync_later
      end
    end

    # In available-credit mode the debt is read from the card's limit (its
    # Available credit field), so a new limit needs a resync just as toggling
    # the flag does. One sync covers both. A form without the flag keeps it.
    def update_lunchflow(settings)
      provider_account = account.provider_account_for("LunchflowAccount")
      return unless provider_account.present?

      if settings&.key?(:treat_balance_as_available_credit)
        provider_account.update!(
          treat_balance_as_available_credit: ActiveModel::Type::Boolean.new.cast(settings[:treat_balance_as_available_credit])
        )
      end

      flag_changed = provider_account.saved_change_to_treat_balance_as_available_credit?
      limit_changed = provider_account.treat_balance_as_available_credit? &&
        account.accountable.reload.available_credit != @available_credit_before
      provider_account.lunchflow_item.sync_later if flag_changed || limit_changed
    end

    def update_simplefin(settings)
      return if settings.blank?

      update_setting(
        provider_type: "SimplefinAccount",
        attribute: :balance_sign_override,
        value: balance_sign_override(settings)
      ) { |provider_account| provider_account.simplefin_item.sync_later }
    end

    def update_sophtron(settings)
      return true if settings.blank?

      provider_account = account.provider_account_for("SophtronAccount")
      return true unless provider_account.present?

      override = balance_sign_override(settings)
      provider_account.apply_balance_sign_override!(override)
      true
    rescue StandardError => e
      DebugLogEntry.capture(
        category: "provider_sync_error",
        level: "error",
        message: "Failed to apply Sophtron balance sign override",
        source: "CreditCard::ProviderSettings#update_sophtron",
        provider_key: "sophtron",
        family: account.family,
        account: account,
        account_provider: provider_account&.account_provider,
        metadata: { error_class: e.class.name, error_message: e.message, balance_sign_override: override }
      )
      false
    end

    def balance_sign_override(settings)
      settings[:balance_sign_override].presence_in(BALANCE_SIGN_OVERRIDES)
    end

    def update_setting(provider_type:, attribute:, value:)
      provider_account = account.provider_account_for(provider_type)
      return unless provider_account.present?

      provider_account.update!(attribute => value)
      yield provider_account if provider_account.saved_change_to_attribute?(attribute)
    end
end
