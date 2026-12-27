# frozen_string_literal: true

# Transaction imports that need no choices: upload a file, look at what it
# holds, publish it. A file that leaves something to choose is refused, for the
# import flow in the web app.
class Api::V1::AutomaticImportsController < Api::V1::BaseController
  include Api::V1::ImportLookup

  before_action -> { authorize_scope!(:read) }, only: :show
  before_action -> { authorize_scope!(:write) }, except: :show
  before_action :set_import, except: :create
  before_action :ensure_accounts_writable, only: %i[destroy publish]

  # GET /api/v1/automatic_imports/:id
  def show
    render_overview
  end

  # POST /api/v1/automatic_imports
  def create
    file = file_from_upload
    return unless file

    account = writable_account_param
    return if performed?

    @import = TransactionImport::AutoConfiguration.new(user: current_resource_owner, account: account).create!(file.read)
    render_overview status: :created
  rescue TransactionImport::AutoConfiguration::ChoiceRequired => e
    render_refused(e.code, e.message)
  end

  # POST /api/v1/automatic_imports/:id/publish
  #
  # Repeating it does not import anything twice.
  def publish
    return render_refused("not_publishable", "The import needs choices only the web app offers") if @import.awaiting_publish? && !@import.publishable?
    return render_import_forbidden("Guests cannot create categories or tags") if import_policy.adds_forbidden_labels?

    return render_import_conflict("already_importing", "The same file is being imported right now") unless @import.publish_once

    render_overview status: :accepted
  rescue Import::MaxRowCountExceededError
    render_refused("too_many_rows", "The file has more than #{@import.max_row_count} rows")
  end

  # DELETE /api/v1/automatic_imports/:id
  #
  # Only before anything was imported, as deleting an import deletes its
  # transactions.
  def destroy
    deleted = @import.with_lock { @import.awaiting_publish? && !@import.data_committed? && @import.destroy }
    return head :no_content if deleted

    render_import_conflict("already_published", "The import has already been published")
  end

  private

    def set_import
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      @import = current_resource_owner.family.imports
        .viewable_by(current_resource_owner)
        .where(type: "TransactionImport", account_statement_id: nil, import_session_id: nil)
        .find(params[:id])
    end

    def ensure_accounts_writable
      render_import_forbidden unless @import.accounts_writable_by?(current_resource_owner)
    end
end
