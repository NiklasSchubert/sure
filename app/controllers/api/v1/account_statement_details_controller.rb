# frozen_string_literal: true

# The file of a statement and how its balances compare with the account's, for
# everyone who sees the statement on the web.
class Api::V1::AccountStatementDetailsController < Api::V1::BaseController
  include ActiveStorage::Streaming

  before_action -> { authorize_scope!(:read) }
  before_action :set_statement

  # GET /api/v1/account_statements/:id/download
  def download
    # API keys carry no session, which the blob routes require, so the file is sent here.
    send_blob_stream @statement.original_file.blob, disposition: :attachment
  end

  # GET /api/v1/account_statements/:id/reconciliation
  def reconciliation
    @checks = @statement.reconciliation_checks
  end

  private

    def set_statement
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      @statement = current_resource_owner.family.account_statements
        .viewable_by(current_resource_owner)
        .find(params[:id])
    end
end
