# frozen_string_literal: true

# Which category, tag, account or account type a value of the file becomes.
class Api::V1::ImportSetupMappingsController < Api::V1::BaseController
  include Pagy::Backend
  include Api::V1::ImportSetupSteps

  before_action -> { authorize_scope!(:read) }, only: :index
  before_action -> { authorize_scope!(:write) }, only: :update
  before_action :set_setup
  before_action :ensure_changeable, only: :update

  # GET /api/v1/imports/:import_id/setup/mappings?step=categories
  def index
    @step = steps.find { |step| step.name == params[:step] }
    raise InvalidFilterError, "step must be one of: #{steps.map(&:name).join(", ")}" unless @step

    @per_page = safe_per_page_param
    @pagy, @mappings = pagy_array(@step.mappings, page: safe_page_param, limit: @per_page)
  end

  # PATCH /api/v1/imports/:import_id/setup/mappings/:id
  #
  # Takes a target_id, or create to make a new record of the value. Without
  # either the value goes nowhere.
  def update
    raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

    @mapping = @import.mappings.find(params[:id])
    @step = steps.find { |step| step.mapping_class.name == @mapping.type }
    raise ActiveRecord::RecordNotFound unless @step

    @step.choose!(@mapping, target_id: params[:target_id].presence, create: ActiveModel::Type::Boolean.new.cast(params[:create]) || false)
    render :show
  end

  private

    def steps
      @steps ||= @setup.mapping_steps(current_resource_owner)
    end
end
