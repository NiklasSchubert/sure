# frozen_string_literal: true

# What the statement JSON needs to know about its reader. Loaded once per
# request, so that a page of statements takes no query per row.
module Api::V1::AccountStatementRendering
  extend ActiveSupport::Concern

  included do
    helper_method :accessible_account_ids, :statement_manageable?
  end

  private

    def accessible_account_ids
      @accessible_account_ids ||= current_resource_owner.accessible_accounts.pluck(:id).to_set
    end

    # AccountStatement#manageable_by? for a statement of the user's family
    def statement_manageable?(statement)
      return false unless AccountStatement.statement_manager?(current_resource_owner)

      statement.account_id.nil? || writable_account_ids.include?(statement.account_id)
    end

    def writable_account_ids
      @writable_account_ids ||= current_resource_owner.family.accounts.writable_by(current_resource_owner).pluck(:id).to_set
    end
end
