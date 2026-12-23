# frozen_string_literal: true

# What the web's transfer drawer shows, and the fields it edits in place.
class Api::V1::TransferDetailsController < Api::V1::BaseController
  include Api::V1::TransferLookup

  EDITABLE = %w[notes category_id tag_ids investment_contribution].freeze
  private_constant :EDITABLE

  InvalidParam = Class.new(StandardError)
  private_constant :InvalidParam

  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, only: :update
  before_action :set_transfer
  before_action :ensure_edit_permission, only: :update

  # GET /api/v1/transfers/:id/details
  def show
  end

  # PATCH /api/v1/transfers/:id/details
  def update
    details = { notes: notes_param, category_id: category_id_param }.slice(*changes.keys.map(&:to_sym))
    tag_ids = tag_ids_param
    contributes = investment_contribution_param

    Transfer.transaction do
      # The transfer row before any side, the order every other writer uses.
      Transfer.lock.find(@transfer.id)
      editor = Transfer::Editor.new(@transfer)
      editor.update_details!(details)
      editor.update_tags!(tag_ids) if changes.key?(:tag_ids)
      @transfer.update_investment_contribution!(contributes) if changes.key?(:investment_contribution)
    end

    @transfer = Transfer.find(@transfer.id)
    render :show
  rescue InvalidParam => e
    render_validation_error(e.message)
  rescue ActiveRecord::RecordInvalid => e
    render_validation_error(e.record.errors.full_messages.to_sentence)
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_transfer
      load_accessible_transfer(params[:transfer_id])
    end

    # As on the web, tags need less than the other fields.
    def ensure_edit_permission
      level = changes.keys == [ "tag_ids" ] ? :annotate : :write
      [ @transfer.from_account, @transfer.to_account ].all? do |account|
        require_api_account_permission!(account, level, resource: "transfer")
      end
    end

    def changes
      @changes ||= begin
        transfer = params.require(:transfer)
        raise ActionController::ParameterMissing, :transfer unless transfer.is_a?(ActionController::Parameters)

        named = transfer.slice(*EDITABLE)
        raise ActionController::ParameterMissing, EDITABLE.to_sentence if named.empty?

        named
      end
    end

    def notes_param
      notes = changes[:notes]
      raise InvalidParam, "notes must be text" unless notes.nil? || (notes.is_a?(String) && notes.exclude?("\0"))

      notes
    end

    def category_id_param
      return unless changes.key?(:category_id)
      raise InvalidParam, "This transfer has no category" unless @transfer.categorizable?

      id = changes[:category_id].presence
      return if id.nil?
      raise InvalidParam, "Unknown category id" unless valid_uuid?(id) && family.categories.exists?(id: id)

      id
    end

    def tag_ids_param
      return unless changes.key?(:tag_ids)

      ids = changes[:tag_ids]
      raise InvalidParam, "tag_ids must be an array of tag ids" unless ids.is_a?(Array)
      raise InvalidParam, "Unknown tag id" unless ids.all? { |id| valid_uuid?(id) }

      known_ids = family.tags.where(id: ids).ids
      raise InvalidParam, "Unknown tag id" unless known_ids.size == ids.map(&:downcase).uniq.size

      known_ids
    end

    def investment_contribution_param
      return unless changes.key?(:investment_contribution)

      enabled = changes[:investment_contribution]
      raise InvalidParam, "investment_contribution must be true or false" unless [ true, false ].include?(enabled)
      unless @transfer.investment_contribution_switchable?
        raise InvalidParam, "Only a confirmed transfer into an investment account can be an investment contribution"
      end

      enabled
    end
end
