# frozen_string_literal: true

json.partial! "api/v1/recurring_transactions/recurring_transaction", recurring_transaction: recurring_suggestion
json.display_name recurring_suggestion.display_name
json.minor_unit_conversion Money::Currency.new(recurring_suggestion.currency).minor_unit_conversion
json.can_change can_change?(recurring_suggestion)
