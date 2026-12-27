# frozen_string_literal: true

# The rows of an import as they were read, to correct them or leave them out.
class Api::V1::ImportSetupRowsController < Api::V1::BaseController
  include Pagy::Backend
  include Api::V1::ImportSetupSteps

  before_action -> { authorize_scope!(:read) }, only: :index
  before_action -> { authorize_scope!(:write) }, except: :index
  before_action :set_setup
  before_action :ensure_changeable, except: :index
  before_action :set_row, except: :index

  # GET /api/v1/imports/:import_id/setup/rows
  def index
    @per_page = safe_per_page_param
    @pagy, @rows = if params[:invalid] == "true"
      pagy_array(@setup.invalid_rows, page: safe_page_param, limit: @per_page)
    else
      pagy(@import.rows_ordered, page: safe_page_param, limit: @per_page)
    end
  end

  # PATCH /api/v1/imports/:import_id/setup/rows/:id
  def update
    values = params.permit(*@setup.editable_row_fields).to_h.transform_values { |value| value.to_s.delete("\0") }
    @row.update_and_sync(values)
    render :show
  end

  # DELETE /api/v1/imports/:import_id/setup/rows/:id
  def destroy
    @setup.leave_out!(@row)
    head :no_content
  end

  private

    def set_row
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      @row = @import.rows.find(params[:id])
    end
end
