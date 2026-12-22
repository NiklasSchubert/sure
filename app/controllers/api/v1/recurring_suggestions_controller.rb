# frozen_string_literal: true

# The series detection found, waiting for someone to confirm or dismiss them.
class Api::V1::RecurringSuggestionsController < Api::V1::BaseController
  include Pagy::Backend
  include Api::V1::RecurringFeatureGuard
  include Api::V1::BillChanges

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, except: :index
  before_action :ensure_recurring_enabled
  before_action :set_recurring_suggestion, except: :index
  before_action :ensure_series_writable, except: :index

  # GET /api/v1/recurring_suggestions
  def index
    suggestions = accessible_series.suggested
                                   .includes(:account, :merchant, :recurrence_rules)
                                   .order(:next_expected_date, :id)

    @per_page = safe_per_page_param
    @pagy, @recurring_suggestions = pagy(suggestions, page: safe_page_param, limit: @per_page)
  end

  # POST /api/v1/recurring_suggestions/:id/confirm
  def confirm
    settle_as("active")
  end

  # POST /api/v1/recurring_suggestions/:id/dismiss
  #
  # Detection never suggests an ended series again.
  def dismiss
    settle_as("ended")
  end

  private

    def set_recurring_suggestion
      @recurring_suggestion = accessible_series.find(params[:id])
    end

    def ensure_series_writable
      require_series_write_permission!(@recurring_suggestion)
    end

    def settle_as(status)
      settled = @recurring_suggestion.with_lock do
        next false unless @recurring_suggestion.suggested?

        @recurring_suggestion.update!(status: status)
      end
      return render :show if settled

      render_invalid_state("This suggestion has already been reviewed")
    end
end
