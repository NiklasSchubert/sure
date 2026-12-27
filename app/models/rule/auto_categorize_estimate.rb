# Names the provider that will actually categorize, and prices against it.
#
# Without a provider both are nil. LlmUsage has no pricing for some models (e.g.
# Jev), so their cost is nil and the reader is told so instead of given a figure.
Rule::AutoCategorizeEstimate = Data.define(:model, :cost) do
  def self.for(family, transaction_count:)
    model = Ai.plan(:categorize, family:)&.model&.name
    return new(model: nil, cost: nil) if model.blank?

    cost = LlmUsage.estimate_auto_categorize_cost(
      transaction_count: transaction_count,
      category_count: family.categories.count,
      model: model
    )

    new(model: model, cost: cost)
  end
end
