# frozen_string_literal: true

# Budget amounts arrive in major units, as the web budget form sends them.
module Api::V1::BudgetAmountParam
  private

    # nil for anything but a finite number of at least 0
    def parse_budget_amount(raw)
      amount = BigDecimal(raw.to_s, exception: false)
      amount if amount&.finite? && amount >= 0
    end
end
