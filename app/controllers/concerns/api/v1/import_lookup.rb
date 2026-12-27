# frozen_string_literal: true

# What the controllers that set up, publish and undo an import share.
module Api::V1::ImportLookup
  extend ActiveSupport::Concern

  included do
    helper_method :current_resource_owner, :import_policy

    rescue_from Import::Setup::Refused do |refusal|
      render_refused(refusal.code, refusal.message)
    end
    rescue_from ActiveRecord::RecordInvalid do |error|
      render_refused("validation_failed", error.record.errors.full_messages.to_sentence)
    end
    rescue_from CSV::MalformedCSVError do
      render_refused("unreadable_file", "The file is not a readable CSV file")
    end
  end

  private

    def set_import
      id = params[:import_id] || params[:id]
      raise ActiveRecord::RecordNotFound unless valid_uuid?(id)

      @import = current_resource_owner.family.imports.viewable_by(current_resource_owner).find(id)
    end

    def import_policy
      @import_policy ||= ImportPolicy.new(current_resource_owner, @import)
    end

    # What becomes of an import: its state, preview and result.
    def render_overview(status: :ok)
      @publishable = Import::Setup.supports?(@import) && @import.awaiting_publish? && @import.publishable?
      @preview = TransactionImport::Preview.new(@import, current_resource_owner) if @publishable && @import.is_a?(TransactionImport)
      # The job can fail after its data was saved
      @data_committed = @import.complete? || (@import.failed? && @import.data_committed?)
      @revert_counts = @import.revert_counts if @data_committed || @import.revert_failed?
      @imported_entries = @import.entries.where(parent_entry_id: nil) if @data_committed
      render "api/v1/import_overviews/show", status: status
    end

    def file_from_upload
      file = params[:file]
      unless file.respond_to?(:read) && file.respond_to?(:original_filename)
        render_validation_error("file is required (multipart/form-data)")
        return
      end
      if file.size > Import.max_csv_size
        render_refused("file_too_large", "File is too large. Maximum size is #{Import.max_csv_size / 1.megabyte}MB.")
        return
      end
      unless Import::ALLOWED_CSV_MIME_TYPES.include?(file.content_type)
        render_refused("invalid_file_type", "Invalid file type. Please upload a CSV file.")
        return
      end

      file
    end

    # The account to import into, nil when none is given or it was refused.
    def writable_account_param
      return if params[:account_id].blank?

      account = current_resource_owner.accessible_accounts.find_by(id: params[:account_id]) if valid_uuid?(params[:account_id])
      unless account
        render_json({ error: "not_found", message: "Account not found" }, status: :not_found)
        return
      end

      account if require_api_account_permission!(account)
    end

    def render_import_forbidden(message = "You do not have write access to all accounts of this import")
      render_json({ error: "forbidden", message: message }, status: :forbidden)
    end

    def render_import_conflict(code, message)
      render_json({ error: code, message: message }, status: :conflict)
    end

    def render_refused(code, message)
      render_json({ error: code, message: message, errors: [ message ] }, status: :unprocessable_entity)
    end
end
