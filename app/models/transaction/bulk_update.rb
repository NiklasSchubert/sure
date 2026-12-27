# Gives several entries the same values, as far as the user's rights to each
# account go.
class Transaction::BulkUpdate
  # @param attributes [Hash] what Entry.bulk_update! takes. Blank values change
  #   nothing, except an empty list of tag_ids, which clears the tags.
  def initialize(user:, entry_ids:, attributes:)
    @user = user
    @entry_ids = entry_ids
    @attributes = attributes
  end

  # @return [Integer] how many entries were changed
  # @raise [ActiveRecord::RecordInvalid] when nothing was changed
  def save!
    # Owners and full_control shares may change every field; read_write shares
    # may only annotate (notes, category, merchant, tags), as on a single entry.
    # Read-only and unshared accounts are left out entirely.
    # Skip split parents from bulk update - update children instead
    rows = family.entries.joins(:account).merge(Account.annotatable_by(user))
                 .excluding_split_parents
                 .where(id: entry_ids)
                 .pluck(:id, Account.writable_by_sql(user))
    full_ids = rows.select(&:last).map(&:first).uniq
    annotate_ids = rows.map(&:first).uniq - full_ids

    changed_ids = []
    collect_changed = ->(entry) { changed_ids << entry.entryable_id }

    updated = Entry.transaction do
      # The two groups below lock their rows in different orders. Lock the full
      # selection first, so requests with opposite permissions cannot deadlock.
      Entry.lock_for_bulk_update!(full_ids + annotate_ids)

      update_entries(full_ids, family_scoped_attributes, &collect_changed) +
        update_entries(annotate_ids, annotations, &collect_changed)
    end

    Rule.apply_immediately_later(family, changed_ids)
    updated
  end

  private

    attr_reader :user, :entry_ids, :attributes

    def family
      user.family
    end

    def update_entries(ids, values, &on_change)
      return 0 if ids.empty?

      family.entries.where(id: ids).includes(:entryable)
            .bulk_update!(values, update_tags: values.key?(:tag_ids), &on_change)
    end

    def annotations
      family_scoped_attributes.slice(*AccountShare::ANNOTATE_ENTRY_ATTRIBUTES, *AccountShare::ANNOTATE_TRANSACTION_ATTRIBUTES)
    end

    # Resolve category, merchant and tag IDs through the family so IDs
    # belonging to another family are dropped instead of being attached.
    def family_scoped_attributes
      @family_scoped_attributes ||= begin
        scoped = attributes.dup

        if scoped[:category_id].present?
          scoped[:category_id] = family.categories.where(id: scoped[:category_id]).pick(:id)
        end

        if scoped[:merchant_id].present?
          scoped[:merchant_id] = family.available_merchants_for(user).where(id: scoped[:merchant_id]).pick(:id)
        end

        if scoped.key?(:tag_ids)
          tag_ids = Array.wrap(scoped[:tag_ids]).reject(&:blank?)
          resolved = tag_ids.any? ? family.tags.where(id: tag_ids).pluck(:id) : []

          # Tags were requested but none belong to this family: leave the entries'
          # tags alone instead of wiping them. An explicit empty list still clears.
          if tag_ids.any? && resolved.empty?
            scoped.delete(:tag_ids)
          else
            scoped[:tag_ids] = resolved
          end
        end

        scoped
      end
    end
end
