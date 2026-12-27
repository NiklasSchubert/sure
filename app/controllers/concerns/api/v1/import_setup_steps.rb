# frozen_string_literal: true

# The steps of setting up one import, which only takes changes before it is
# published.
module Api::V1::ImportSetupSteps
  extend ActiveSupport::Concern

  include Api::V1::ImportLookup

  private

    def set_setup
      set_import
      return render_refused("unsupported_type", "This kind of import is set up in the web app") unless Import::Setup.supports?(@import)

      @setup = Import::Setup.new(@import)
    end

    def ensure_changeable
      return render_import_conflict("already_published", "The import has already been published") unless @import.awaiting_choices?

      render_import_forbidden("You cannot change this import") unless import_policy.update?
    end

    def render_setup(status: :ok)
      render "api/v1/import_setups/show", status: status
    end
end
