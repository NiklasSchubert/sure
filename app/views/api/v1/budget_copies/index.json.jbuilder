# frozen_string_literal: true

# Whether a month can have several budgets, so that the owner matters
json.personal_budgets @personal_budgets

json.budget_copies @month_copies do |month_copy|
  # null for the household budget, as in a budget's own owner
  json.owner month_copy.owner && { id: month_copy.owner.id, name: month_copy.owner.display_name }

  json.target do
    # null while the month has no budget
    json.id month_copy.target.id
    json.extract! month_copy.target, :name, :start_date, :end_date
  end

  json.source do
    json.extract! month_copy.source, :id, :name, :start_date, :end_date
  end
end
