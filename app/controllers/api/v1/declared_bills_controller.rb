# frozen_string_literal: true

# Creates and edits recurring bills and income as the web's bill dialogs do,
# schedule included. Ids are those of the recurring transactions.
class Api::V1::DeclaredBillsController < Api::V1::BaseController
  include Api::V1::RecurringFeatureGuard

  # The web's edit dialog offers a kind and a category only for these.
  EDITABLE_BILL_TYPES = %w[bill subscription installment other].freeze
  CREATE_PRESETS = [ *RecurringTransaction::FrequencyPreset::PRESETS, RecurringTransaction::FrequencyPreset::INTERVAL ].freeze
  UPDATE_PRESETS = [ *CREATE_PRESETS, RecurringTransaction::FrequencyPreset::CUSTOM ].freeze
  DATE_ATTRIBUTES = %i[renews_on trial_ends_on cancelled_on].freeze
  SCHEDULE_NUMBER_ATTRIBUTES = %i[
    frequency_day_of_month frequency_second_day_of_month frequency_weekday frequency_month_of_year
  ].freeze

  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, only: %i[create update destroy]
  # Removing predates the bills preview on the web and stays outside its gate.
  before_action :ensure_recurring_enabled, only: %i[show create update]
  before_action :set_recurring_transaction, only: %i[show update destroy]
  before_action :ensure_series_writable, only: %i[update destroy]

  # GET /api/v1/declared_bills/:id
  def show
    render_bill
  end

  # POST /api/v1/declared_bills
  def create
    attrs = with_account_id(create_params)
    attrs[:first_due_on] = parse_date(attrs[:first_due_on])&.iso8601
    @recurring_transaction = RecurringTransaction::DeclaredBill.new(
      family: current_resource_owner.family,
      user: current_resource_owner,
      attrs: attrs
    ).build
    check_frequency_preset(attrs, allowed: CREATE_PRESETS)
    check_amount_fits(attrs)

    if @recurring_transaction.errors.none? && RecurringTransaction::DeclaredBill.save(@recurring_transaction)
      render_bill(status: :created)
    else
      render_invalid("Recurring transaction could not be created")
    end
  end

  # PATCH /api/v1/declared_bills/:id
  def update
    attrs = update_attributes
    check_update_attributes(attrs)

    if @recurring_transaction.errors.none? && editor.update(attrs)
      editor.refresh_next_expected_date!
      render_bill
    else
      render_invalid("Recurring transaction could not be updated")
    end
  rescue ActiveRecord::RecordNotUnique
    @recurring_transaction.errors.add(:base, t("recurring_transactions.create.already_exists"))
    render_invalid("Recurring transaction could not be updated")
  end

  # DELETE /api/v1/declared_bills/:id
  def destroy
    editor.remove!

    render_json({ message: "Recurring transaction deleted successfully" })
  rescue ActiveRecord::RecordInvalid
    render_invalid("Recurring transaction could not be deleted")
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_recurring_transaction
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      @recurring_transaction = current_resource_owner.family.recurring_transactions
        .accessible_by(current_resource_owner)
        .find(params[:id])
    end

    # A series without an account carries no account gate, as on the web.
    def ensure_series_writable
      account = @recurring_transaction.account
      require_api_account_permission!(account, :write, resource: "recurring transaction") if account
    end

    def editor
      @editor ||= RecurringTransaction::Editor.new(@recurring_transaction, user: current_resource_owner)
    end

    def create_params
      params.require(:declared_bill).permit(
        :name, :amount, :currency, :first_due_on, :frequency_preset,
        :frequency_interval, :frequency_interval_unit,
        :payment_url, :autopay, :notes, :bank_reference, :reference_only, :is_income, :category_id
      )
    end

    def update_params
      params.require(:declared_bill).permit(
        :name, :amount, :bill_type, :category_id,
        :payment_url, :autopay, :notes, :bank_reference, :reference_only,
        :renews_on, :trial_ends_on, :cancelled_on, :end_after_count,
        :frequency_preset, :frequency_day_of_month, :frequency_second_day_of_month,
        :frequency_weekday, :frequency_month_of_year, :frequency_interval, :frequency_interval_unit,
        :frequency_once_on
      )
    end

    # The account is resolved to one the user can write to, never assigned, so
    # it is handed over beside the permitted fields.
    def with_account_id(permitted)
      fields = params.require(:declared_bill)
      return permitted.to_h unless fields.key?(:account_id)

      permitted.to_h.merge(account_id: fields[:account_id].to_s)
    end

    # Income and transfers take no category, so one sent for them is ignored,
    # as it is when income is created.
    def update_attributes
      attrs = with_account_id(update_params)
      # The column takes no null, and creating reads one as off too.
      attrs[:autopay] = ActiveModel::Type::Boolean.new.cast(attrs[:autopay]) || false if attrs.key?(:autopay)
      editable_kind? ? attrs : attrs.except(:category_id)
    end

    # The web's form can only send well-formed values. Assigning a malformed
    # one would clear the field, store a zero or raise, so it is reported first.
    def check_update_attributes(attrs)
      check_frequency_preset(attrs, allowed: UPDATE_PRESETS)
      check_schedule_numbers(attrs)
      check_dates(attrs)
      check_amount(attrs)
      check_amount_fits(attrs)
      check_bill_type(attrs)
      check_category(attrs)
    end

    def check_frequency_preset(attrs, allowed:)
      preset = attrs[:frequency_preset]
      details_without_preset = preset.blank? && attrs.keys.any? { |key| key.start_with?("frequency_") }

      if details_without_preset
        @recurring_transaction.errors.add(:frequency_preset, :blank)
      elsif preset.present? && allowed.exclude?(preset)
        @recurring_transaction.errors.add(:frequency_preset, :inclusion)
      end
    end

    # The picker's to_i would read "friday" as 0, which is Sunday.
    def check_schedule_numbers(attrs)
      SCHEDULE_NUMBER_ATTRIBUTES.each do |attribute|
        next if attrs[attribute].blank? || attrs[attribute].to_s.match?(/\A-?\d+\z/)

        @recurring_transaction.errors.add(attribute, :not_an_integer)
      end
    end

    def check_dates(attrs)
      DATE_ATTRIBUTES.each do |attribute|
        next if attrs[attribute].blank? || parse_date(attrs[attribute])

        @recurring_transaction.errors.add(attribute, :invalid)
      end
    end

    def check_amount(attrs)
      return unless attrs.key?(:amount)

      amount = parse_decimal(attrs[:amount])
      return if amount && !amount.zero?

      @recurring_transaction.errors.add(:base, t("recurring_transactions.create.amount_invalid"))
    end

    def check_amount_fits(attrs)
      amount = parse_decimal(attrs[:amount])
      return if amount.nil?

      column = RecurringTransaction.columns_hash["amount"]
      limit = 10**(column.precision - column.scale)
      return if amount.abs.round(column.scale) < limit

      @recurring_transaction.errors.add(:amount, :less_than, count: limit)
    end

    def check_bill_type(attrs)
      return unless attrs.key?(:bill_type)

      allowed = editable_kind? ? EDITABLE_BILL_TYPES : [ @recurring_transaction.bill_type ]
      @recurring_transaction.errors.add(:bill_type, :inclusion) if allowed.exclude?(attrs[:bill_type])
    end

    def check_category(attrs)
      return if attrs[:category_id].blank?
      return if current_resource_owner.family.categories.exists?(id: attrs[:category_id])

      @recurring_transaction.errors.add(:base, t("recurring_transactions.create.category_invalid"))
    end

    def editable_kind?
      EDITABLE_BILL_TYPES.include?(@recurring_transaction.bill_type)
    end

    def render_bill(status: :ok)
      @recurring_transaction.reload
      editor.assign_frequency_form_state

      render :show, status: status
    end

    def render_invalid(message)
      render_json({
        error: "validation_failed",
        message: message,
        errors: @recurring_transaction.errors.full_messages
      }, status: :unprocessable_entity)
    end
end
