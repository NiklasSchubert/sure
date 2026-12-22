# frozen_string_literal: true

json.partial! "recurring_occurrence", recurring_occurrence: @occurrence
json.recorded_payment_id @recorded_payment_id if @recorded_payment_id
