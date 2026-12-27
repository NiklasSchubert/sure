# frozen_string_literal: true

entries = readable_entries_of(@transfer)
readable_side = ->(transaction) { transaction if entries.include?(transaction.entry) }
outflow = readable_side.call(@transfer.outflow_transaction)
inflow = readable_side.call(@transfer.inflow_transaction)

json.id @transfer.id
json.status @transfer.status
json.transfer_type @transfer.transfer_type
json.notes @transfer.notes

# Null for a side in an account the user cannot see
json.outflow_transaction do
  outflow ? json.partial!("api/v1/transfers/transaction_side", transaction: outflow) : json.null!
end
json.inflow_transaction do
  inflow ? json.partial!("api/v1/transfers/transaction_side", transaction: inflow) : json.null!
end
json.fee_transactions @transfer.fee_transactions.select { |fee| entries.include?(fee.entry) } do |fee|
  json.partial! "api/v1/transfers/transaction_side", transaction: fee
end

# The category belongs to the outflow. Budgets leave out most transfers, and
# those take none.
json.category_editable @transfer.categorizable?
category = outflow&.category
if category
  json.category do
    json.id category.id
    json.name category.name
  end
else
  json.category nil
end
json.tag_ids((outflow || inflow).tag_ids)
json.investment_contribution_switchable @transfer.investment_contribution_switchable?
json.investment_contribution @transfer.investment_contribution?

json.can_update transfer_permitted?(@transfer, :write)
json.can_update_tags transfer_permitted?(@transfer, :annotate)
json.can_remove transfer_removable?(@transfer)
json.can_mark_as_recurring transfer_permitted?(@transfer, :write) && !@transfer.from_account.family.recurring_transactions_disabled?

# The same rows the transactions endpoint lists, for a client that caches them
json.transactions entries.map(&:entryable), partial: "api/v1/transactions/transaction",
                                            as: :transaction,
                                            transfer_hint_ids: transfer_hint_ids_for(entries.map(&:entryable))
