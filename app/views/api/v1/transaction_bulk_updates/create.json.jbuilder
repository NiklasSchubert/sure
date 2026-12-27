# frozen_string_literal: true

json.updated_count @updated_count

# The selected ones as they are now, changed or not
json.transactions @transactions, partial: "api/v1/transactions/transaction",
                                 as: :transaction,
                                 split_parent_ids: @split_parent_entry_ids,
                                 transfer_hint_ids: transfer_hint_ids_for(@transactions)
