# frozen_string_literal: true

# What publishing a transaction import will do, worked out from its rows.
class TransactionImport::Preview
  SAMPLE_SIZE = 5

  Total = Data.define(:income, :expenses)
  SampleRow = Data.define(:date, :name, :money, :account_name, :category_name)

  def initialize(import, user)
    @import = import
    @user = user
  end

  def period
    @period ||= rows.map(&:date_iso).minmax
  end

  # Per currency. A row has the stored sign, so money coming in is negative.
  def totals
    rows.group_by { |row| currency_of(row) }.map do |currency, currency_rows|
      incoming, outgoing = currency_rows.map(&:signed_amount).partition(&:negative?)
      Total.new(income: Money.new(-incoming.sum, currency), expenses: Money.new(outgoing.sum, currency))
    end
  end

  # Names with the number of their transactions. An account without an id is
  # created, or hidden from the user, who then only gets to see the file's name.
  def accounts
    rows.group_by { |row| [ visible_account_of(row), hidden_account?(row) ] }.map do |(account, hidden), account_rows|
      { id: account&.id, name: account&.name || account_rows.first.account, hidden: hidden, transactions_count: account_rows.size }
    end
  end

  # How many rows publishing merges into a transaction that is already there.
  def updated_transactions_count
    existing_transactions[:updated]
  end

  # How many rows publishing adds although their transaction is already there:
  # the import leaves alone what a provider synced and the parts of a split.
  def doubled_transactions_count
    existing_transactions[:doubled]
  end

  def new_categories
    new_names("Import::CategoryMapping")
  end

  def new_tags
    new_names("Import::TagMapping")
  end

  def sample_rows
    rows.first(SAMPLE_SIZE).map do |row|
      SampleRow.new(
        date: row.date_iso,
        name: row.name,
        money: Money.new(row.signed_amount, currency_of(row)),
        account_name: visible_account_of(row)&.name || row.account,
        category_name: category_name_of(row)
      )
    end
  end

  private

    attr_reader :import, :user

    def rows
      @rows ||= import.rows.sort_by(&:source_row_number)
    end

    def mappings
      @mappings ||= import.mappings.includes(:mappable).index_by { |mapping| [ mapping.type, mapping.key.to_s ] }
    end

    def account_of(row)
      import.account || mappings[[ "Import::AccountMapping", row.account ]]&.mappable
    end

    def visible_account_of(row)
      account_of(row) unless hidden_account?(row)
    end

    def hidden_account?(row)
      account = account_of(row)
      account.present? && accessible_account_ids.exclude?(account.id)
    end

    def accessible_account_ids
      @accessible_account_ids ||= user.accessible_accounts.pluck(:id).to_set
    end

    # As TransactionImport#import! chooses it
    def currency_of(row)
      return row.currency if import.currency_col_label.present?

      account_of(row)&.currency.presence || import.family.currency
    end

    def category_name_of(row)
      mapping = mappings[[ "Import::CategoryMapping", row.category ]]
      return unless mapping

      mapping.mappable&.name || (mapping.key if mapping.creatable?)
    end

    # Each existing transaction counts for one row, as in TransactionImport#import!
    def existing_transactions
      @existing_transactions ||= begin
        mergeable, untouchable = existing_entries.partition { |entry| entry.external_id.nil? && entry.parent_entry_id.nil? }
        mergeable_counts = mergeable.map { |entry| [ *key_of(entry), entry.name ] }.tally
        untouchable_counts = untouchable.map { |entry| key_of(entry) }.tally

        new_rows = rows.reject { |row| claim(mergeable_counts, [ *key_of_row(row), row.name ]) }
        doubled = new_rows.count { |row| claim(untouchable_counts, key_of_row(row)) }
        { updated: rows.size - new_rows.size, doubled: doubled }
      end
    end

    def existing_entries
      Entry.where(account_id: rows.map { |row| visible_account_of(row)&.id }.uniq.compact, entryable_type: "Transaction", date: period.first..period.last)
        .select(:id, :account_id, :date, :amount, :currency, :name, :external_id, :parent_entry_id)
    end

    def key_of(entry)
      [ entry.account_id, entry.date.iso8601, entry.amount, entry.currency ]
    end

    def key_of_row(row)
      [ account_of(row)&.id, row.date_iso, row.signed_amount, currency_of(row) ]
    end

    def claim(counts, key)
      return false unless counts.fetch(key, 0).positive?

      counts[key] -= 1
      true
    end

    def new_names(mapping_type)
      mappings.values.select { |mapping| mapping.type == mapping_type && mapping.creatable? }.map(&:key).sort
    end
end
