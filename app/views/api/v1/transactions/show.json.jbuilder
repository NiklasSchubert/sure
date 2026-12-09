# frozen_string_literal: true

json.partial! "api/v1/transactions/transaction", transaction: @transaction, transfer_hint_ids: transfer_hint_ids_for([ @transaction ])
