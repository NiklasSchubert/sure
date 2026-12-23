# frozen_string_literal: true

# Finds the transfer a request names and says what its user may do with it,
# for the controllers rendering "api/v1/transfer_details/show".
module Api::V1::TransferLookup
  extend ActiveSupport::Concern

  # Its view renders whole transactions
  include Api::V1::TransactionLookup

  included do
    rescue_from ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout, with: :render_interrupted

    helper_method :readable_entries_of, :transfer_permitted?, :transfer_removable?
  end

  private

    # Not a refusal: the sync is queued after the commit, so the change may
    # have been saved. Every action here is safe to repeat.
    def render_interrupted(error)
      Rails.logger.warn("Transfer request interrupted: #{error.class} #{error.message}")
      render_json({ error: "temporarily_unavailable", message: "The transfer is being changed elsewhere, try again" }, status: :service_unavailable)
    end

    # Seeing one side is enough, as for the web's unlinking: the other account
    # may not be shared with the user.
    def load_accessible_transfer(id)
      raise ActiveRecord::RecordNotFound unless valid_uuid?(id)

      readable_ids = family.transactions
        .joins(entry: :account)
        .merge(Account.accessible_by(current_resource_owner))
        .select(:id)
      scope = Transfer.where(id: id)
      @transfer = scope.where(inflow_transaction_id: readable_ids)
        .or(scope.where(outflow_transaction_id: readable_ids))
        .first!
    end

    def family
      current_resource_owner.family
    end

    # Both sides and the fees, without what sits in accounts the user cannot see.
    def readable_entries_of(transfer)
      transactions = [ transfer.outflow_transaction, transfer.inflow_transaction, *transfer.fee_transactions ]
      transactions.map(&:entry).select { |entry| readable_account_ids.include?(entry.account_id) }
    end

    def readable_account_ids
      @readable_account_ids ||= family.accounts.accessible_by(current_resource_owner).pluck(:id).to_set
    end

    def transfer_permitted?(transfer, level)
      [ transfer.from_account, transfer.to_account ].all? do |account|
        AccountPolicy.new(current_resource_owner, account).permits?(level)
      end
    end

    def transfer_removable?(transfer)
      account = Transfer::Unlinker.new(transfer, user: current_resource_owner).permission_account
      AccountPolicy.new(current_resource_owner, account).permits?(:write)
    end
end
