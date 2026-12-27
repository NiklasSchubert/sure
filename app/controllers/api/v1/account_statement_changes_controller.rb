# frozen_string_literal: true

# Edits statements of the Statement Vault, files them under accounts and deletes
# them, by the web's rules.
class Api::V1::AccountStatementChangesController < Api::V1::BaseController
  include Api::V1::AccountStatementRendering

  TEXTS = { institution_name_hint: 200, account_name_hint: 200, account_last4_hint: 4, currency: 3 }.freeze
  DATES = %i[period_start_on period_end_on].freeze
  # What the columns of the balances hold
  BALANCE_LIMIT = 10**15

  before_action -> { authorize_scope!(:write) }
  before_action :ensure_statement_manager
  before_action :set_statement
  before_action :ensure_write_access_to_linked_account

  # PATCH /api/v1/account_statements/:id
  #
  # Details left out stay as they are, empty ones are cleared.
  def update
    details = TEXTS.map { |name, max_length| [ name, text_param(name, max_length) ] } +
      DATES.map { |name| [ name, date_param(name) ] } +
      AccountStatement::BALANCE_FIELDS.map { |name| [ name.to_sym, balance_param(name) ] }

    return render_statement if @statement.update_details(details.to_h.slice(*params.keys.map(&:to_sym)))

    render_json({
      error: "validation_failed",
      message: "Statement could not be changed",
      errors: @statement.errors.full_messages
    }, status: :unprocessable_entity)
  end

  # PATCH /api/v1/account_statements/:id/link
  #
  # Without an account_id the suggested account is taken.
  def link
    account_id = params[:account_id].presence || @statement.suggested_account_id
    return render_validation_error("account_id is required, as no account is suggested") if account_id.blank?

    account = find_account(account_id)
    return render_json({ error: "not_found", message: "Account not found" }, status: :not_found) unless account
    return unless require_api_account_permission!(account)

    @statement.link_to_account!(account)
    render_statement
  end

  # PATCH /api/v1/account_statements/:id/unlink
  def unlink
    @statement.unlink!
    render_statement
  end

  # PATCH /api/v1/account_statements/:id/reject
  def reject
    @statement.reject_match!
    render_statement
  end

  # DELETE /api/v1/account_statements/:id
  def destroy
    return head :no_content if @statement.destroy

    render_in_use
  rescue ActiveRecord::InvalidForeignKey
    # An import arrived after the model's check for imports
    render_in_use
  end

  private

    def ensure_statement_manager
      return if AccountStatement.statement_manager?(current_resource_owner)

      render_json({
        error: "forbidden",
        message: "The Statement Vault requires an admin or member role"
      }, status: :forbidden)
    end

    def set_statement
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      @statement = current_resource_owner.family.account_statements
        .viewable_by(current_resource_owner)
        .includes(:account, :suggested_account)
        .find(params[:id])
    end

    def ensure_write_access_to_linked_account
      require_api_account_permission!(@statement.account) if @statement.account
    end

    def find_account(id)
      current_resource_owner.accessible_accounts.find_by(id: id) if valid_uuid?(id)
    end

    def text_param(name, max_length)
      text = params[name].to_s.strip
      raise InvalidFilterError, "#{name} must have at most #{max_length} characters" if text.length > max_length

      text.presence
    end

    def date_param(name)
      return if params[name].blank?

      parse_date(params[name]) || raise(InvalidFilterError, "#{name} must be an ISO 8601 date")
    end

    def balance_param(name)
      return if params[name].blank?

      balance = parse_decimal(params[name])
      raise InvalidFilterError, "#{name} must be a number" unless balance && balance.abs < BALANCE_LIMIT

      balance
    end

    def render_statement
      render "api/v1/account_statements/show"
    end

    def render_in_use
      render_json({
        error: "in_use",
        message: "The statement cannot be deleted because an import uses it"
      }, status: :conflict)
    end
end
