# frozen_string_literal: true

# Family- and share-scoped lookup of the account a nested resource belongs to.
module Api::V1::AccountLookup
  extend ActiveSupport::Concern

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_account
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:account_id])

      @account = current_resource_owner.family.accounts.accessible_by(current_resource_owner).find(params[:account_id])
    rescue ActiveRecord::RecordNotFound
      render_json({ error: "not_found", message: "Account not found" }, status: :not_found)
    end

    def ensure_account_write_permission
      require_api_account_permission!(@account)
    end

    def account_writable?
      AccountPolicy.new(current_resource_owner, @account).permits?(:write)
    end
end
