# frozen_string_literal: true

# What the web's account menus do besides editing.
class Api::V1::AccountActionsController < Api::V1::BaseController
  include Api::V1::AccountLookup

  before_action :ensure_write_scope
  before_action :set_account
  before_action :ensure_account_write_permission, except: %i[set_default remove_default]

  # POST /api/v1/accounts/:account_id/enable
  def enable
    @account.enable! if @account.disabled?
    render_details
  end

  # POST /api/v1/accounts/:account_id/disable
  def disable
    @account.disable! if @account.active?
    render_details
  end

  # POST /api/v1/accounts/:account_id/set_default
  def set_default
    unless @account.eligible_for_transaction_default?
      return render_validation_error(I18n.t("accounts.set_default.depository_only"))
    end

    current_resource_owner.update!(default_account: @account)
    render_details
  end

  # POST /api/v1/accounts/:account_id/remove_default
  def remove_default
    current_resource_owner.update!(default_account: nil) if current_resource_owner.default_account_id == @account.id
    render_details
  end

  # POST /api/v1/accounts/:account_id/unlink
  def unlink
    unless current_resource_owner.admin?
      return render_json({ error: "forbidden", message: I18n.t("accounts.not_authorized") }, status: :forbidden)
    end
    return render_validation_error(I18n.t("accounts.unlink.not_linked")) unless @account.linked?

    problem = unlink_problem
    return render_validation_error(I18n.t("accounts.unlink.error", error: problem)) if problem

    render_details
  end

  # POST /api/v1/accounts/:account_id/reconcile_all
  def reconcile_all
    unless @account.family.manual_reconciliation?
      return render_json({ error: "feature_disabled", message: I18n.t("api.accounts.reconciliation_disabled") }, status: :forbidden)
    end

    status = params[:reconciled_status].to_s
    unless Entry.reconciled_statuses.key?(status)
      return render_validation_error(I18n.t("accounts.reconcile_all.invalid_status"))
    end
    return render_validation_error(I18n.t("accounts.reconcile_all.not_manual_account")) unless @account.manual?

    render_json({ updated: Entry.set_reconciled_status_for_account!(@account, status) })
  end

  private

    # Nil once the account is unlinked.
    def unlink_problem
      @account.unlink_provider!
      nil
    rescue ActiveRecord::RecordInvalid => e
      e.message
    rescue StandardError => e
      Rails.logger.error "Failed to unlink account #{@account.id}: #{e.message}"
      I18n.t("accounts.unlink.generic_error")
    end

    def render_details
      @account.reload
      render "api/v1/account_details/show"
    end
end
