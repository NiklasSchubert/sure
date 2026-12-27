# Creates and changes accounts from what the account forms submit.
class Account::Form
  attr_reader :account, :error

  def initialize(account, logo_choice: nil)
    @account = account
    @logo_choice = logo_choice.presence
  end

  # @raise [ActiveRecord::RecordInvalid]
  def self.create!(attributes, family:, owner:, logo_choice: nil)
    opening_balance_date = begin
      attributes[:opening_balance_date].presence&.to_date
    rescue Date::Error
      nil
    end || (Time.zone.today - 2.years)
    # A new account has no sales to restate, so it starts on the default method.
    account_attributes = attributes.except(:opening_balance_date, :cost_basis_method)
    logo_chosen = logo_choice.present? || attributes[:logo].present?

    account = Account.transaction do
      family.accounts.create_and_sync(
        account_attributes.merge(owner: owner, logo_chosen: logo_chosen),
        opening_balance_date: opening_balance_date
      ).tap(&:lock_saved_attributes!)
    end

    new(account, logo_choice: logo_choice).tap { |form| form.apply_logo_choice(uploaded: attributes[:logo].present?) }
  end

  # Returns whether it was saved. If not, +error+ says why and the account
  # keeps the submitted attributes, unsaved.
  def update(attributes)
    # Assigning a balance can fail before the normal update path assigns the
    # other submitted fields. Keep them available for the 422 form without
    # persisting them.
    update_params = attributes.except(:balance, :opening_balance_date, :cost_basis_method)
    # Every account type is saved here; only one with trades has lots to
    # sell. Applied after the other fields, since the same form can change a
    # crypto account's subtype and with it whether the account trades.
    cost_basis_method = attributes[:cost_basis_method]
    previous_cost_basis_method = account.cost_basis_method
    uploaded = attributes[:logo].present?
    # An uploaded logo is meant to be seen, so it takes over from Brandfetch.
    update_params[:logo_selection] = "automatic" if uploaded
    # An icon picked or uploaded in the form wins over the automatic fetch
    # that a new domain would otherwise queue.
    account.logo_chosen = @logo_choice.present? || uploaded

    # The balance change and the attribute update are one form, so they commit
    # or roll back as one. `set_current_balance` writes a valuation and the
    # account's cached balance; before this, a validation failing on the
    # attributes (a half-filled loan rate change, say) returned 422 with the
    # balance half of the rejected form already committed.
    saved = with_update_lock do
      # Loan updates already hold a row-lock transaction. Use a savepoint so
      # Rollback undoes these writes without being swallowed by that outer scope.
      Account.transaction(requires_new: true) do
        # Handle balance update if the value actually changed
        if attributes[:balance].present? && attributes[:balance].to_d != account.balance
          result = account.set_current_balance(attributes[:balance].to_d)
          unless result.success?
            account.assign_attributes(update_params)
            @error = result.error
            raise ActiveRecord::Rollback
          end
        end

        # Update remaining account attributes. Note: currency is intentionally allowed
        # here so all account types (depositories, credit cards, loans, etc.) can
        # have their currency changed via this shared update path.
        # One save: lock_saved_attributes! below locks what this save changed,
        # and a second save would leave it nothing to lock.
        account.assign_attributes(update_params)
        account.cost_basis_method = cost_basis_method if cost_basis_method && account.supports_trades?
        unless account.save
          @error = account.errors.full_messages.join(", ")
          raise ActiveRecord::Rollback
        end

        # Inside the transaction, as `create!` does: the locks are saved with
        # `update!`, and a raise there after the commit left the balance and the
        # attributes above in place behind a failed request.
        account.lock_saved_attributes!

        true
      rescue ActiveRecord::RecordInvalid => e
        @error = e.record.errors.full_messages.join(", ").presence || e.message
        raise ActiveRecord::Rollback
      end
    end
    return false unless saved

    apply_logo_choice(uploaded: uploaded)
    # The stored figures were worked out under the old method; a sync restates
    # them. Compared by hand: lock_saved_attributes! saves again, which clears
    # saved_change_to_cost_basis_method?.
    account.sync_later if account.cost_basis_method != previous_cost_basis_method
    true
  end

  # Whether the icon picked in the form, if any, could be applied.
  def logo_applied?
    @logo_applied != false
  end

  # The icon picked in the form downloads only on save, after the account
  # committed, and an upload in the same submit wins over it.
  def apply_logo_choice(uploaded:)
    return if @logo_choice.nil? || uploaded

    @logo_applied = account.choose_logo(@logo_choice) ? true : false
    # The choice held back the automatic fetch; with it gone, that fetch
    # replaces or drops an automatic icon left from an earlier domain.
    AccountLogoFetchJob.perform_paced(account) unless @logo_applied
  end

  private
    # Loan updates merge the rate schedule with what a provider wrote meanwhile.
    def with_update_lock
      return yield unless account.loan?

      account.accountable.with_schedule_lock do
        # The account row is locked too, but the request loaded it before the lock.
        account.reload
        yield
      end
    end
end
