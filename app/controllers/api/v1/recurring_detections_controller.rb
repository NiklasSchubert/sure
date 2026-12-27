# frozen_string_literal: true

# The family's switch for recurring transactions, and the web's "Identify
# Patterns" and "Clean Up Stale". Like the web, it lets every member of the
# family use them.
class Api::V1::RecurringDetectionsController < Api::V1::BaseController
  before_action :ensure_read_scope, only: :show
  before_action -> { authorize_scope!(:write) }, except: :show

  # GET /api/v1/recurring_detection
  def show
    render_switch
  end

  # PATCH /api/v1/recurring_detection
  def update
    enabled = params[:enabled]
    return render_validation_error("enabled must be true or false") unless [ true, false ].include?(enabled)

    family.update!(recurring_transactions_disabled: !enabled)
    render_switch
  end

  # POST /api/v1/recurring_detection/identify
  def identify
    identified_count = RecurringTransaction::Pipeline.new(family).run_with_lock!(backfill: true)
    if identified_count.nil?
      return render_json({ error: "already_running", message: t("recurring_transactions.identify_already_running") }, status: :conflict)
    end

    render_json({ identified_count: identified_count })
  end

  # POST /api/v1/recurring_detection/cleanup
  def cleanup
    render_json({ cleaned_up_count: RecurringTransaction.cleanup_stale_for(family) })
  end

  private

    def family
      current_resource_owner.family
    end

    def render_switch
      render_json({ enabled: !family.recurring_transactions_disabled? })
    end
end
