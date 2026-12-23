# frozen_string_literal: true

# Transaction imports that need no choices: upload a file, look at what it
# holds, publish it. A file that leaves something to choose is refused, for the
# import flow in the web app.
class Api::V1::AutomaticImportsController < Api::V1::BaseController
  PUBLISHABLE_STATUSES = %w[pending failed].freeze

  helper_method :current_resource_owner

  before_action -> { authorize_scope!(:read) }, only: :show
  before_action -> { authorize_scope!(:write) }, except: :show
  before_action :set_import, except: :create
  before_action :ensure_accounts_writable, only: %i[destroy publish]

  # GET /api/v1/automatic_imports/:id
  def show
    render_import
  end

  # POST /api/v1/automatic_imports
  def create
    file = params[:file]
    return render_validation_error("file is required (multipart/form-data)") unless file.respond_to?(:read) && file.respond_to?(:original_filename)
    return render_file_too_large if file.size > Import.max_csv_size
    return render_invalid_file_type unless Import::ALLOWED_CSV_MIME_TYPES.include?(file.content_type)

    if params[:account_id].present?
      account = find_account
      return render_json({ error: "not_found", message: "Account not found" }, status: :not_found) unless account
      return unless require_api_account_permission!(account)
    end

    @import = TransactionImport::AutoConfiguration.new(user: current_resource_owner, account: account).create!(file.read)
    render_import status: :created
  rescue TransactionImport::AutoConfiguration::ChoiceRequired => e
    render_refused(e.code, e.message)
  end

  # POST /api/v1/automatic_imports/:id/publish
  #
  # Repeating it does not import anything twice.
  def publish
    return render_refused("not_publishable", "The import needs choices only the web app offers") if waiting? && !@import.publishable?
    if current_resource_owner.guest? && @import.creates_categories_or_tags?
      return render_json({ error: "forbidden", message: "Guests cannot create categories or tags" }, status: :forbidden)
    end

    return render_already_importing unless publish_once

    render_import status: :accepted
  rescue Import::MaxRowCountExceededError
    render_refused("too_many_rows", "The file has more than #{@import.max_row_count} rows")
  end

  # DELETE /api/v1/automatic_imports/:id
  #
  # Only before anything was imported, as deleting an import deletes its
  # transactions.
  def destroy
    deleted = @import.with_lock { waiting? && !@import.data_committed? && @import.destroy }
    return head :no_content if deleted

    render_json({ error: "already_published", message: "The import has already been published" }, status: :conflict)
  end

  private

    def set_import
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      @import = current_resource_owner.family.imports
        .viewable_by(current_resource_owner)
        .where(type: "TransactionImport", account_statement_id: nil, import_session_id: nil)
        .find(params[:id])
    end

    def find_account
      return unless valid_uuid?(params[:account_id])

      current_resource_owner.accessible_accounts.find_by(id: params[:account_id])
    end

    def ensure_accounts_writable
      return if @import.accounts_writable_by?(current_resource_owner)

      render_json({ error: "forbidden", message: "You do not have write access to all accounts of this import" }, status: :forbidden)
    end

    def waiting?
      @import.status.in?(PUBLISHABLE_STATUSES)
    end

    # Of several requests only the one that changes the status starts a job.
    # False when the same file is just being imported: neither import would see
    # the transactions of the other.
    def publish_once
      previous_status = @import.status
      # Leaves alone the inserts that refer to the family
      claimed = @import.family.with_lock("FOR NO KEY UPDATE") do
        return false if twin_importing?

        Import.where(id: @import.id, status: PUBLISHABLE_STATUSES)
          .update_all(status: "importing", error: nil, updated_at: Time.current)
      end
      @import.reload
      @import.publish_later if claimed.positive?
      true
    rescue StandardError
      @import.update_columns(status: previous_status) if claimed&.positive?
      raise
    end

    def twin_importing?
      return false if @import.checksum.nil?

      @import.family.imports.importing.where.not(id: @import.id)
        .exists?(checksum: @import.checksum, account_id: @import.account_id)
    end

    def render_already_importing
      render_json({ error: "already_importing", message: "The same file is being imported right now" }, status: :conflict)
    end

    def render_import(status: :ok)
      @publishable = waiting? && @import.publishable?
      @preview = TransactionImport::Preview.new(@import) if @publishable
      # The job can fail after its transactions were saved
      @data_committed = @import.complete? || (@import.failed? && @import.data_committed?)
      @imported_entries = @import.entries.where(parent_entry_id: nil) if @data_committed
      render :show, status: status
    end

    def render_file_too_large
      render_refused("file_too_large", "File is too large. Maximum size is #{Import.max_csv_size / 1.megabyte}MB.")
    end

    def render_invalid_file_type
      render_refused("invalid_file_type", "Invalid file type. Please upload a CSV file.")
    end

    def render_refused(code, message)
      render_json({ error: code, message: message, errors: [ message ] }, status: :unprocessable_entity)
    end
end
