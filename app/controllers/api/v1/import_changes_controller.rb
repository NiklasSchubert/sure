# frozen_string_literal: true

# Shows what becomes of an import, publishes and undoes it, by the rules of the
# web's import pages.
class Api::V1::ImportChangesController < Api::V1::BaseController
  include Api::V1::ImportLookup

  before_action -> { authorize_scope!(:read) }, only: :overview
  before_action -> { authorize_scope!(:write) }, except: :overview
  before_action :set_import
  before_action :ensure_changeable_by_user, except: :overview

  # GET /api/v1/imports/:id/overview
  def overview
    render_overview
  end

  # POST /api/v1/imports/:id/publish
  #
  # Repeating it does not import anything twice.
  def publish
    return render_refused("unsupported_type", "This kind of import is published in the web app") unless Import::Setup.supports?(@import)
    return render_import_forbidden unless import_policy.writable?
    return render_refused("not_publishable", "Some choices of the import are still open") if @import.awaiting_publish? && !@import.publishable?
    return render_import_forbidden("Guests cannot create categories or tags") if import_policy.adds_forbidden_labels?

    return render_import_conflict("already_importing", "The same file is being imported right now") unless @import.publish_once

    render_overview status: :accepted
  rescue Import::MaxRowCountExceededError
    render_refused("too_many_rows", "The file has more than #{@import.max_row_count} rows")
  end

  # POST /api/v1/imports/:id/revert
  #
  # Removes what the import added. The rows stay, to be published again.
  def revert
    return render_import_forbidden unless import_policy.destroy?

    return render_import_conflict("not_revertable", "Only a finished import can be undone") unless @import.revert_once

    render_overview status: :accepted
  end

  # POST /api/v1/imports/:id/cancel
  #
  # Gives up on a background job that got lost, so that it can be tried again.
  def cancel
    return render_import_conflict("not_cancellable", "The import is still running") unless @import.force_fail!

    render_overview
  end

  # DELETE /api/v1/imports/:id
  def destroy
    return render_import_forbidden unless import_policy.destroy?
    return head :no_content if @import.with_lock { @import.awaiting_publish? && @import.destroy }

    render_import_conflict("not_deletable", "Undo a finished import first, and wait for one that is running")
  end

  private

    def ensure_changeable_by_user
      render_import_forbidden("You cannot change this import") unless import_policy.change?
    end
end
