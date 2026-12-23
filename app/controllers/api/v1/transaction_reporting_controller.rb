# frozen_string_literal: true

# Sets how budgets and reports treat a transaction, as "Exclude" and "One-time"
# in the settings of the web's transaction drawer do.
class Api::V1::TransactionReportingController < Api::V1::BaseController
  include Api::V1::TransactionLookup

  class NotOffered < StandardError
    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end
  end
  private_constant :NotOffered

  SWITCHES = %i[excluded one_time].freeze

  before_action :ensure_write_scope
  before_action :set_transaction
  before_action :ensure_account_write_permission
  before_action :set_choices

  # PATCH /api/v1/transactions/:transaction_id/reporting
  def update
    rule_input = nil
    changed = false

    Entry.transaction do
      # In the order of the split methods, so that a split at the same time waits
      @entry.entryable.lock!
      @entry.lock!
      refuse_what_the_web_does_not_offer

      rule_input = @entry.rule_input_snapshot
      @entry.update!(chosen_attributes)
      changed = @entry.saved_changes_affect_balances?
      protect_from_bank_sync if changed
    end

    if changed
      @entry.sync_account_later
      @entry.apply_immediate_rules_later(changed_from: rule_input)
    end

    @transaction.reload
    render "api/v1/transactions/show"
  rescue NotOffered => e
    render_json({ error: e.code, message: e.message, errors: [ e.message ] }, status: :unprocessable_entity)
  rescue ActiveRecord::RecordInvalid => e
    render_json({
      error: "validation_failed",
      message: "Transaction could not be updated",
      errors: e.record.errors.full_messages
    }, status: :unprocessable_entity)
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_transaction
      load_accessible_transaction(params[:transaction_id])
    end

    def ensure_account_write_permission
      require_api_account_permission!(@entry.account, :write, resource: "transaction")
    end

    def set_choices
      @choices = SWITCHES.filter { |switch| params.key?(switch) }.index_with { |switch| params[switch] }
      return render_validation_error("Pass excluded, one_time or both") if @choices.empty?

      invalid = @choices.find { |_, choice| [ true, false ].exclude?(choice) }
      render_validation_error("#{invalid.first} must be true or false") if invalid
    end

    def refuse_what_the_web_does_not_offer
      if @choices.key?(:excluded) && @entry.split_parent?
        raise NotOffered.new("split_parent", "A split transaction stays excluded, because its parts are counted instead")
      end

      if @choices.key?(:one_time) && @entry.split_child?
        raise NotOffered.new("split_child", "A part of a split cannot be marked as one-time")
      end
    end

    def chosen_attributes
      attributes = {}
      attributes[:excluded] = @choices[:excluded] if @choices.key?(:excluded)
      attributes[:entryable_attributes] = { id: @entry.entryable_id, kind: chosen_kind } if @choices.key?(:one_time)
      attributes
    end

    # Switching off what was never on must not turn a transfer into spending.
    def chosen_kind
      return "one_time" if @choices[:one_time]

      @entry.entryable.one_time? ? "standard" : @entry.entryable.kind
    end

    def protect_from_bank_sync
      @entry.lock_saved_attributes!
      @entry.mark_user_modified!
      @entry.entryable.lock_attr!(:tag_ids) if @entry.entryable.tags.any?
    end
end
