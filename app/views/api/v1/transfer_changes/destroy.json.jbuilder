# frozen_string_literal: true

json.transactions @transactions, partial: "api/v1/transactions/transaction",
                                 as: :transaction,
                                 transfer_hint_ids: transfer_hint_ids_for(@transactions)
json.removed_transaction_ids @removed_transaction_ids
