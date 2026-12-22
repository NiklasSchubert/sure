class RecurringTransaction
  # What a user may change on a saved series, by the rules every client shares.
  class Editor
    # Resolved in apply_identity rather than mass-assigned.
    IDENTITY_ATTRIBUTES = %i[name amount account_id].freeze

    attr_reader :series, :user

    def initialize(series, user:)
      @series = series
      @user = user
    end

    # `attrs` are permitted form fields, so only the given keys change. Returns
    # false with the reasons in series.errors, and then nothing is saved.
    def update(attrs)
      series.assign_attributes(attrs.except(*IDENTITY_ATTRIBUTES))
      apply_identity(attrs)
      apply_frequency
      apply_installment_plan

      # save would wipe the errors added above while validating, so they are
      # checked first.
      series.errors.none? && series.save
    end

    # Lists read the cached next_expected_date, which a new cadence alone
    # leaves on the old date until the next payment is matched.
    def refresh_next_expected_date!
      return unless @cadence_changed

      upcoming = series.next_open_occurrence&.effective_due_on || first_date_from_anchor
      series.update_columns(next_expected_date: upcoming) if upcoming
    end

    # A detected row is removed by tombstoning it rather than deleting it: the
    # pattern is still in the bank data, so a hard delete lasts only until the
    # next sync rebuilds it. `ended` is the marker dismissing a suggestion
    # already leaves, and the Identifier will not claim or recreate one.
    #
    # A hand-declared bill has no pattern behind it, so nothing would bring it
    # back and it is deleted outright.
    def remove!
      if series.manual?
        series.destroy!
      else
        series.update!(status: "ended")
      end
    end

    # Pre-fills the frequency picker's virtual attributes from the series'
    # rules so the form shows the current cadence.
    def assign_frequency_form_state
      detection = FrequencyPreset.detect(series)

      series.frequency_preset = detection.key
      series.frequency_day_of_month = detection.day_of_month
      series.frequency_second_day_of_month = detection.second_day_of_month
      series.frequency_weekday = detection.weekday
      series.frequency_month_of_year = detection.month_of_year
      series.frequency_interval = detection.interval
      series.frequency_interval_unit = detection.interval_unit
      # Switching to Once starts from the date the bill is next due, not its
      # first due date, which is long past for an older bill.
      series.frequency_once_on = detection.once_on || series.next_due_date
    end

    private
      # The anchor of a declared bill is its first due date, and rules alone
      # know nothing of it.
      def first_date_from_anchor
        day_before_anchor = series.anchor_date&.yesterday
        series.schedule.first_occurrence_after([ Date.current, day_before_anchor ].compact.max)
      end

      # A bill outliving its own price is the normal case, and the only way to
      # record a rise used to be delete-and-recreate, which takes the occurrences
      # and allocations with it. So name, amount and account are editable, but
      # resolved rather than mass-assigned:
      #
      #   account  must be one this user can reach, or a crafted account_id
      #            would point a bill at another family's account
      #   amount   is stored negative for income, so assigning the raw field
      #            would flip a paycheck into a bill
      #
      # first_due_on stays create-only. It seeds the schedule and does nothing on
      # a persisted series, so offering it would be a field that silently fails.
      # The day a bill falls due is edited through the frequency picker.
      #
      # Currency deliberately does not follow the account: it shapes the schedule
      # and is tied to existing allocations, and the allocator already converts
      # cross-currency payments.
      def apply_identity(attrs)
        series.name = attrs[:name] if attrs.key?(:name)
        apply_amount(attrs[:amount].to_d.abs) if attrs[:amount].present?
        apply_account(attrs[:account_id]) if attrs.key?(:account_id)
      end

      def apply_amount(magnitude)
        # Checked on the input: assigning it already rounded to the column.
        if RecurringTransaction.storable_amount?(magnitude)
          series.amount = series.typed_income? ? -magnitude : magnitude
        else
          series.errors.add(:base, I18n.t("recurring_transactions.create.amount_too_precise"))
        end
      end

      # Blank means "any account"; a present id that does not resolve must
      # not silently detach the bill from its account. Writable, not merely
      # visible: attaching a series to an account changes what that
      # account's owners see, so a read-only share cannot be a destination.
      def apply_account(account_id)
        if account_id.blank?
          series.account = nil
        elsif (account = Account.writable_by(user).find_by(id: account_id))
          series.account = account
        else
          series.errors.add(:account, :invalid)
        end
      end

      def apply_frequency
        @cadence_changed = FrequencyPreset.apply(
          series,
          preset: series.frequency_preset,
          day_of_month: series.frequency_day_of_month,
          second_day_of_month: series.frequency_second_day_of_month,
          weekday: series.frequency_weekday,
          month_of_year: series.frequency_month_of_year,
          interval: series.frequency_interval,
          interval_unit: series.frequency_interval_unit,
          once_on: series.frequency_once_on
        )

        # A hand-set cadence is intent, not a guess for detection to correct.
        series.pin_schedule if @cadence_changed
      end

      def apply_installment_plan
        return unless series.typed_installment? && series.end_after_count.present?

        series.end_mode = "after_count"
        series.anchor_date ||= series.last_occurrence_date
      end
  end
end
