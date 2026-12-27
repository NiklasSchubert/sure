class Import::MappingsController < ApplicationController
  include ViewableImports
  include ImportGuestGuardable

  before_action :set_import
  before_action :require_import_editable!

  def update
    @mapping = @import.mappings.find(params[:id])

    @mapping.choose!(mappable_id: mapping_params[:mappable_id], value: mapping_params[:value])

    redirect_back_or_to import_confirm_path(@import)
  end

  private
    def mapping_params
      params.require(:import_mapping).permit(:key, :mappable_id, :value)
    end

    def set_import
      @import = viewable_imports.find(params[:import_id])
    end
end
