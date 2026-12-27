# frozen_string_literal: true

# Creates, changes and deletes accounts by the rules of the web's forms.
class Api::V1::AccountChangesController < Api::V1::BaseController
  include Api::V1::AccountLookup
  include Api::V1::AccountAttributes

  wrap_parameters false

  before_action :ensure_write_scope
  before_action :set_account, except: :create
  before_action :ensure_account_write_permission, only: :update

  rescue_from ActiveRecord::RecordInvalid do |error|
    render_validation_error(error.record&.errors&.full_messages&.join(", ").presence || error.message)
  end
  rescue_from Property::Form::Error do |error|
    render_validation_error(error.message)
  end
  rescue_from ActiveModel::RangeError, ActiveRecord::RangeError do
    render_validation_error(I18n.t("api.accounts.number_too_large"))
  end

  # POST /api/v1/accounts
  def create
    accountable_class = Accountable.from_type(submitted[:account_type].to_s.camelize)
    return render_validation_error(I18n.t("api.accounts.invalid_type")) unless accountable_class

    problem = problem_with_account(accountable_class) || problem_with_new_account(accountable_class)
    return render_validation_error(problem) if problem

    @account = accountable_class == Property ? create_property : create_account(accountable_class)
    render_details(status: :created)
  end

  # PATCH /api/v1/accounts/:account_id
  def update
    problem = problem_with_account(@account.accountable.class, current_subtype: @account.subtype) || problem_with_change
    return render_validation_error(problem) if problem
    return update_property if @account.property?

    provider_settings = CreditCard::ProviderSettings.new(@account) if @account.credit_card?
    form = Account::Form.new(@account)
    return render_validation_error(form.error) unless form.update(changed_attributes)

    unless provider_settings.nil? || provider_settings.update(submitted_card_settings)
      @warning = I18n.t("credit_cards.update.sophtron_balance_sign_error")
    end

    render_details
  end

  # DELETE /api/v1/accounts/:account_id
  def destroy
    return unless require_api_account_permission!(@account, :owner)
    return render_validation_error(I18n.t("accounts.destroy.cannot_delete_linked")) if @account.linked?

    return render_deletion_failure if @account.destroy_later == false

    head :no_content
  rescue StandardError => e
    Rails.logger.error "Failed to schedule account #{@account.id} for deletion: #{e.message}"
    render_deletion_failure
  end

  private

    def family
      current_resource_owner.family
    end

    def new_attributes(accountable_class)
      account_attributes(accountable_class).merge(
        accountable_type: accountable_class.name,
        currency: submitted[:currency].presence&.upcase || family.currency
      )
    end

    def create_account(accountable_class)
      Account::Form.create!(
        new_attributes(accountable_class).merge(
          balance: submitted_balance,
          opening_balance_date: submitted[:opening_balance_date]
        ),
        family: family,
        owner: current_resource_owner
      ).account
    end

    def create_property
      Account.transaction do
        form = Property::Form.create_draft!(new_attributes(Property), family: family, owner: current_resource_owner)
        form.finish_setup!(balance: submitted_balance, purchase_date: submitted[:opening_balance_date])
        form.account
      end
    end

    def update_property
      form = Property::Form.new(@account)
      attributes = account_attributes(Property).merge(submitted_currency)
      keep_unsubmitted_address_fields(attributes)
      Account.transaction do
        next form.update!(attributes, balance: submitted_balance) unless @account.draft?

        form.update!(attributes)
        form.finish_setup!(balance: submitted_balance, purchase_date: submitted[:opening_balance_date]) if submitted_balance
      end
      render_details
    end

    # Without the id, Rails would replace the stored address by a new one.
    def keep_unsubmitted_address_fields(attributes)
      address = attributes.dig(:accountable_attributes, :address_attributes)
      stored_address = @account.property.address
      address[:id] = stored_address.id if address && stored_address
    end

    def changed_attributes
      settings = submitted.permit(:cost_basis_method).to_h
      settings.merge!(submitted.permit(:enable_category_matcher).to_h) if @account.supports_category_matcher?
      account_attributes(@account.accountable.class).merge(submitted_currency).merge(settings).merge(
        balance: submitted_balance
      )
    end

    def submitted_currency
      submitted[:currency].present? ? { currency: submitted[:currency].upcase } : {}
    end

    def submitted_card_settings
      settings = submitted.permit(card_settings: %i[treat_balance_as_available_credit balance_sign_override])
                          .fetch(:card_settings, {}).to_h.symbolize_keys
      credit = settings.slice(:treat_balance_as_available_credit)
      sign = settings.slice(:balance_sign_override)
      { enable_banking: credit, lunchflow: credit, simplefin: sign, sophtron: sign }
    end

    def problem_with_new_account(accountable_class)
      return I18n.t("api.accounts.name_missing") if submitted[:name].blank?
      return I18n.t("api.accounts.invalid_amount") unless submitted_balance

      problem_with_opening_date
    end

    def problem_with_opening_date
      submitted_date = submitted[:opening_balance_date]
      return if submitted_date.blank?

      date = parse_date(submitted_date)
      is_allowed = date && date > Entry.min_supported_date && date <= Date.current
      I18n.t("api.accounts.invalid_opening_date") unless is_allowed
    end

    def problem_with_change
      return I18n.t("api.accounts.name_missing") if submitted.key?(:name) && submitted[:name].blank?
      return I18n.t("api.accounts.linked_balance") if @account.linked? && changes_balance?

      problem_with_cost_basis || problem_with_rate_changes || problem_with_opening_date
    end

    # The provider sets both, so the web's form of a linked account has neither.
    def changes_balance?
      submitted[:balance].present? || submitted[:currency].present?
    end

    def problem_with_cost_basis
      method = submitted[:cost_basis_method]
      I18n.t("api.accounts.invalid_cost_basis_method") unless method.nil? || Account.cost_basis_methods.key?(method)
    end

    def problem_with_rate_changes
      details = type_attributes(@account.accountable.class)
      I18n.t("loans.edit.stale_rate_schedule") if details.key?(:rate_changes) && details[:rate_schedule_snapshot].blank?
    end

    def render_deletion_failure
      render_json({ error: "deletion_failed", message: I18n.t("accounts.destroy.failed") }, status: :service_unavailable)
    end

    def render_details(status: :ok)
      @account.reload
      render "api/v1/account_details/show", status: status
    end
end
