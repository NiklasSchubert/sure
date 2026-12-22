# frozen_string_literal: true

# The transactions the web's bill dialog offers as the payment.
class Api::V1::RecurringPaymentCandidatesController < Api::V1::BaseController
  include Api::V1::RecurringFeatureGuard
  include Api::V1::BillChanges

  before_action :ensure_read_scope
  before_action :ensure_recurring_enabled

  # GET /api/v1/recurring_occurrences/:recurring_occurrence_id/payment_candidates
  def index
    occurrence = accessible_occurrences.find(params[:recurring_occurrence_id])
    query = params[:q].to_s.delete("\0").strip
    candidates = RecurringTransaction::PaymentCandidates.new(occurrence, user: current_resource_owner)

    # A search answers on its own, so it repeats what the ranked list holds.
    @ranked = query.empty? ? candidates.ranked : []
    ranked_entries = @ranked.map(&:first)
    @others = candidates.others(query: query, except: ranked_entries)

    offered = ranked_entries + @others
    @remaining_by_entry = candidates.remaining_by_entry(offered)
    ActiveRecord::Associations::Preloader.new(records: offered, associations: :account).call
  end
end
