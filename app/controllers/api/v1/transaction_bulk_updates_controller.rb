# frozen_string_literal: true

# Gives several transactions the same date, merchant or notes by the rules of
# the web's bulk edit. What was left out or is blank changes nothing.
class Api::V1::TransactionBulkUpdatesController < Api::V1::BaseController
  include Api::V1::TransactionLookup

  InvalidParam = Class.new(StandardError)
  private_constant :InvalidParam

  before_action -> { authorize_scope!(:write) }

  # POST /api/v1/transactions/bulk_update
  def create
    ids = transaction_ids_param
    attributes = { date: date_param, merchant_id: merchant_id_param, notes: notes_param }.compact
    raise InvalidParam, "Pass date, merchant_id or notes" if attributes.empty?

    accessible = Current.accessible_entries.where(entryable_type: "Transaction", entryable_id: ids)
    @updated_count = Transaction::BulkUpdate.new(
      user: current_resource_owner, entry_ids: accessible.pluck(:id), attributes: attributes
    ).save!

    @transactions = Transaction.where(id: accessible.pluck(:entryable_id))
      .includes(:category, :tags, { merchant: [ :website_logo, { logo_attachment: :blob } ] }, { entry: :account })
      .to_a
    @split_parent_entry_ids = split_parent_entry_ids_for(@transactions)
  rescue InvalidParam => e
    render_validation_error(e.message)
  rescue ActiveRecord::RecordInvalid => e
    render_validation_error(e.record.errors.full_messages.to_sentence)
  end

  private

    def transaction_ids_param
      ids = params[:transaction_ids]
      return ids if ids.is_a?(Array) && ids.any? && ids.all? { |id| valid_uuid?(id) }

      raise InvalidParam, "transaction_ids must be an array of transaction ids"
    end

    def date_param
      return if params[:date].blank?

      parse_date(params[:date]) || raise(InvalidParam, "date must be an ISO 8601 date (YYYY-MM-DD)")
    end

    def merchant_id_param
      id = params[:merchant_id]
      return if id.blank?

      known = valid_uuid?(id) && current_resource_owner.family.available_merchants_for(current_resource_owner).exists?(id: id)
      known ? id : raise(InvalidParam, "Unknown merchant id")
    end

    def notes_param
      notes = params[:notes]
      return if notes.blank?

      notes.is_a?(String) && notes.exclude?("\0") ? notes : raise(InvalidParam, "notes must be text")
    end
end
