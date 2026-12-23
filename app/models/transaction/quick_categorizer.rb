# Categorizes transactions by hand in groups, for the Quick Categorize wizard.
class Transaction::QuickCategorizer
  # @param entries [ActiveRecord::Relation] the family's entries the user may annotate
  def initialize(family, entries)
    @family = family
    @entries = entries
  end

  def uncategorized_count
    entries.uncategorized_transactions.count
  end

  def uncategorized_entries(entry_ids)
    return [] if entry_ids.blank?

    assignable_entries.where(id: entry_ids).uncategorized_transactions.to_a
  end

  # @return [Integer] how many entries have the category now, including those
  #   that had it before
  def categorize!(entry_ids, category)
    changed_transaction_ids = []
    count = update_category!(entry_ids, category) { |entry| changed_transaction_ids << entry.entryable_id }
    Rule.apply_immediately_later(family, changed_transaction_ids)
    count
  end

  private
    attr_reader :family, :entries

    def assignable_entries
      entries.excluding_split_parents
    end

    def update_category!(entry_ids, category, &on_change)
      assignable_entries.where(id: entry_ids).bulk_update!({ category_id: category.id }, &on_change)
    end
end
