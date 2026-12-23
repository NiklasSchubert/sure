# frozen_string_literal: true

module Api::V1::BudgetLinesSharingTotal
  private

    # Changing a line also changes its parent's total and what subcategories
    # without a budget of their own have left.
    def lines_sharing_a_total_with(*changed, budget:)
      top_level_ids = changed.map { |line| top_level_category_id(line) }
      budget.budget_categories.select { |line| top_level_ids.include?(top_level_category_id(line)) }
    end

    def top_level_category_id(budget_category)
      budget_category.category.parent_id || budget_category.category_id
    end
end
