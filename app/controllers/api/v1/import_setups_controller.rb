# frozen_string_literal: true

# Takes a CSV file and the choices it needs before its rows can be imported.
class Api::V1::ImportSetupsController < Api::V1::BaseController
  include Api::V1::ImportSetupSteps

  before_action -> { authorize_scope!(:read) }, only: %i[index show]
  before_action -> { authorize_scope!(:write) }, except: %i[index show]
  before_action :set_setup, except: %i[index create]
  before_action :ensure_changeable, only: %i[update file template]

  # GET /api/v1/import_setups
  #
  # The kinds of import that can be set up here, and which of them are open to
  # the caller.
  def index
    allowed_types = Import::Setup::TYPES
    allowed_types -= Import::FAMILY_CONFIG_TYPES if current_resource_owner.guest?
    render_json({ data: Import::Setup::TYPES.map { |type| { type: type, allowed: allowed_types.include?(type) } } })
  end

  # POST /api/v1/import_setups
  def create
    type = params[:type].to_s
    return render_refused("unsupported_type", "This kind of import is set up in the web app") unless Import::Setup::TYPES.include?(type)
    return if Import::FAMILY_CONFIG_TYPES.include?(type) && !reject_guest_writes!

    file = file_from_upload
    return unless file

    account = writable_account_param if Import::Setup::ACCOUNT_TYPES.include?(type)
    return if performed?

    @setup = Import::Setup.start!(
      family: current_resource_owner.family, type: type, content: file.read, account: account, col_sep: params[:col_sep]
    )
    @import = @setup.import
    render_setup status: :created
  end

  # GET /api/v1/imports/:import_id/setup
  def show
    render_setup
  end

  # PATCH /api/v1/imports/:import_id/setup
  #
  # Reads the rows from the file with the given columns and formats.
  def update
    names = Import::Setup::COLUMN_LABELS + Import::Setup::FORMATS.values.flatten + Import::Setup::AMOUNT_TYPE_CHOICES
    @setup.configure!(params.permit(*names.uniq).to_h)
    render_setup
  end

  # PATCH /api/v1/imports/:import_id/setup/file
  #
  # For a file with another separator, or with lines above its header.
  def file
    rows_to_skip = Integer(params.fetch(:rows_to_skip, @import.rows_to_skip).to_s, 10, exception: false)
    return render_validation_error("rows_to_skip must be a whole number") if rows_to_skip.nil? || rows_to_skip.negative?

    @setup.read_file_again!(col_sep: params.fetch(:col_sep, @import.col_sep).to_s, rows_to_skip: rows_to_skip)
    @setup = Import::Setup.new(Import.find(@import.id))
    @import = @setup.import
    render_setup
  end

  # POST /api/v1/imports/:import_id/setup/template
  #
  # Takes over the choices of the last import of this kind.
  def template
    template = @setup.template
    return render_refused("no_template", "There is no earlier import of this kind") unless template

    @import.apply_template!(template)
    @setup = Import::Setup.new(Import.find(@import.id))
    @import = @setup.import
    render_setup
  end
end
