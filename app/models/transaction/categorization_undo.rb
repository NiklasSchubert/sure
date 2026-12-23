# Takes back a categorization made with Transaction::QuickCategorizer. The state
# before it travels in a signed token, so nothing has to be stored.
class Transaction::CategorizationUndo
  InvalidTokenError = Class.new(StandardError)
  Result = Data.define(:restored_ids, :skipped_ids, :rule_kept, :rule_had_run)

  EXPIRES_IN = 1.hour
  CATEGORY_FIELD = "category_id".freeze
  private_constant :CATEGORY_FIELD

  class << self
    def snapshot(entry)
      {
        "id" => entry.entryable_id,
        "category_lock" => entry.entryable.locked_attributes[CATEGORY_FIELD],
        "user_modified" => entry.user_modified?,
        "other_locks" => other_locks(entry)
      }
    end

    # @param snapshots [Array<Hash>] from .snapshot, taken before the change
    def token_for(user:, category:, snapshots:, rule: nil)
      payload = {
        "category_id" => category.id,
        "transactions" => snapshots,
        "rule" => rule && { "id" => rule.id, "version" => rule_version(rule.reload) }
      }
      verifier.generate(payload, expires_in: EXPIRES_IN, purpose: purpose(user))
    end

    # @raise [InvalidTokenError] when it has expired or belongs to another user
    def from_token(token, user:, entries:)
      new(verifier.verify(token, purpose: purpose(user)), family: user.family, entries: entries)
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      raise InvalidTokenError
    end

    def other_locks(entry)
      (entry.locked_field_names - [ CATEGORY_FIELD ]).sort
    end

    # Changes with the rule's conditions and actions too, as they touch it
    def rule_version(rule)
      rule.updated_at.iso8601(6)
    end

    private
      def verifier
        Rails.application.message_verifier("transaction_categorization_undo")
      end

      def purpose(user)
        "user/#{user.id}"
      end
  end

  # @param entries [ActiveRecord::Relation] the family's entries the user may annotate
  def initialize(payload, family:, entries:)
    @category_id = payload["category_id"]
    @snapshots = payload["transactions"].index_by { |snapshot| snapshot["id"] }
    @created_rule = payload["rule"]
    @family = family
    @entries = entries
  end

  # Skips transactions whose category was changed again. What rules did to them
  # in the meantime stays, and no rules run, which could categorize them anew.
  def apply!
    Entry.transaction do
      restored = locked_entries.select { |entry| entry.entryable.category_id == category_id }
      restored.each { |entry| restore!(entry, snapshots.fetch(entry.entryable_id)) }
      restored_ids = restored.map(&:entryable_id)
      rule = family.rules.find_by(id: created_rule["id"]) if created_rule
      rule_had_run = rule.present? && rule.rule_runs.exists?

      Result.new(
        restored_ids: restored_ids,
        skipped_ids: snapshots.keys - restored_ids,
        rule_kept: rule.present? && !delete_unless_edited!(rule),
        rule_had_run: rule_had_run
      )
    end
  end

  private
    attr_reader :category_id, :snapshots, :created_rule, :family, :entries

    def locked_entries
      ids = entries.excluding_split_parents.where(entryable_type: "Transaction", entryable_id: snapshots.keys).pluck(:id)
      Entry.lock_for_bulk_update!(ids).tap do |locked|
        ActiveRecord::Associations::Preloader.new(records: locked, associations: :entryable).call
      end
    end

    def restore!(entry, snapshot)
      transaction = entry.entryable
      previous_lock = { CATEGORY_FIELD => snapshot["category_lock"] }.compact
      edited_since = self.class.other_locks(entry) != snapshot["other_locks"]

      transaction.update!(
        category_id: nil,
        locked_attributes: transaction.locked_attributes.except(CATEGORY_FIELD).merge(previous_lock)
      )
      entry.update!(user_modified: snapshot["user_modified"]) unless edited_since
    end

    # A rule somebody has edited since is theirs.
    #
    # @return [Boolean] whether it was deleted
    def delete_unless_edited!(rule)
      return false if self.class.rule_version(rule) != created_rule["version"]

      rule.destroy!
      true
    end
end
