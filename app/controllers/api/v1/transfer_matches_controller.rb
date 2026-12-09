# frozen_string_literal: true

# Matches a transaction as a transfer, as the web's "Match transfer" dialog and
# its "Transfer?" hint do. The data rules live in Transfer::Matcher.
class Api::V1::TransferMatchesController < Api::V1::BaseController
  include Api::V1::TransactionLookup

  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, only: [ :create, :destroy ]
  before_action :set_transaction
  before_action :ensure_account_write_permission, only: [ :create, :destroy ]

  # GET /api/v1/transactions/:transaction_id/transfer_match
  #
  # Like the web dialog, it offers only what the user could match with:
  # transactions and accounts they can write to.
  def show
    @candidates = writable_candidates
    @accounts = target_accounts
    render :show
  end

  # POST /api/v1/transactions/:transaction_id/transfer_match
  def create
    counterpart_id = transfer_match_params[:counterpart_transaction_id].presence
    target_account_id = transfer_match_params[:target_account_id].presence
    if counterpart_id.present? == target_account_id.present?
      return render_validation_error("Pass exactly one of counterpart_transaction_id or target_account_id")
    end

    matcher = Transfer::Matcher.new(@transaction)
    if counterpart_id
      counterpart = find_by_uuid(writable_transactions, counterpart_id)
      return render_not_found("Counterpart transaction not found") unless counterpart

      matcher.match_with!(counterpart)
    else
      account = find_by_uuid(target_accounts, target_account_id)
      return render_not_found("Account not found") unless account

      transfer = matcher.match_to_account!(account)
      # A new counterpart for an outflow is a deposit booked on the target
      # account, which can resolve its transfer pledge, as on the web.
      GoalPledge::Reconciler.run_after_commit(transfer.inflow_transaction.entry) if @entry.amount.positive?
    end

    @transaction.reload
    render "api/v1/transactions/show", status: :created
  rescue Transfer::Matcher::Error => e
    render_validation_error(e.message)
  end

  # DELETE /api/v1/transactions/:transaction_id/transfer_match
  #
  # "Not a transfer" on the hint: neither the hint nor the automatic matcher
  # suggests these pairs again.
  def destroy
    current_resource_owner.family.dismiss_transfer_hint!(@transaction, user: current_resource_owner)

    render "api/v1/transactions/show"
  end

  private

    def ensure_read_scope
      authorize_scope!(:read)
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def ensure_account_write_permission
      return if performed?

      require_api_account_permission!(@entry.account, :write)
    end

    def set_transaction
      load_accessible_transaction(params[:transaction_id])
    end

    def transfer_match_params
      params.fetch(:transfer_match, {}).permit(:counterpart_transaction_id, :target_account_id)
    end

    def render_not_found(message)
      render_json({ error: "not_found", message: message }, status: :not_found)
    end

    def find_by_uuid(scope, id)
      scope.find_by(id: id) if valid_uuid?(id)
    end

    def family
      current_resource_owner.family
    end

    def writable_transactions
      family.transactions.joins(entry: :account).merge(Account.writable_by(current_resource_owner))
    end

    def target_accounts
      family.accounts.visible.writable_by(current_resource_owner).where.not(id: @entry.account_id).alphabetically
    end

    def writable_candidates
      matcher = Transfer::Matcher.new(@transaction)
      rows = matcher.candidates
      counterparts = writable_transactions
        .where(id: rows.map { |row| matcher.counterpart_id(row) })
        .includes(entry: :account)
        .index_by(&:id)

      rows.filter_map do |row|
        counterpart = counterparts[matcher.counterpart_id(row)]
        next unless counterpart

        {
          transaction: counterpart,
          days_apart: row.date_diff.to_i,
          previously_rejected: row.rejected_transfer_id.present?
        }
      end
    end
end
