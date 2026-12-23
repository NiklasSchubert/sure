# frozen_string_literal: true

# Files statements of the Statement Vault under accounts and deletes them, by
# the web's rules.
class Api::V1::AccountStatementChangesController < Api::V1::BaseController
  before_action -> { authorize_scope!(:write) }
  before_action :ensure_statement_manager
  before_action :set_statement
  before_action :ensure_write_access_to_linked_account

  helper_method :accessible_account_ids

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

    def accessible_account_ids
      @accessible_account_ids ||= current_resource_owner.accessible_accounts.pluck(:id).to_set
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
