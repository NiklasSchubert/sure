# frozen_string_literal: true

json.partial! "api/v1/recurring_occurrences/recurring_occurrence", recurring_occurrence: @occurrence
json.recorded_payment_id @recorded_payment_id if @recorded_payment_id
