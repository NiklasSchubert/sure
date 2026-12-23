# frozen_string_literal: true

# Sets up a transaction import without asking anything. That takes a file with
# the columns of the sample CSV or of a Sure export, whose dates and amounts can
# be read in one way only and whose accounts are known. Any other file is
# refused and nothing is stored.
class TransactionImport::AutoConfiguration
  class ChoiceRequired < StandardError
    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end
  end

  COLUMN_LABELS = {
    "date" => :date_col_label,
    "amount" => :amount_col_label,
    "name" => :name_col_label,
    "currency" => :currency_col_label,
    "category" => :category_col_label,
    "tags" => :tags_col_label,
    "notes" => :notes_col_label,
    "account" => :account_col_label,
    "account_name" => :account_col_label
  }.freeze
  # Of the sample CSV, whose amounts have the opposite sign of an export's
  SAMPLE_ORDER = %w[date amount name currency category tags account notes].freeze
  EXPORT_ORDER = Family::DataExporter::TRANSACTIONS_CSV_HEADERS.map { |header| header.sub("account_name", "account") }.freeze
  # Without them an export and the sample look the same
  TELLING_COLUMNS = %w[account currency].freeze
  EXPORTED_DATE = /\A\d{4}-\d{2}-\d{2}\z/
  EXPORTED_AMOUNT = /\A-?\d+\.\d+\z/
  # What entries.amount holds
  AMOUNT_LIMIT = 10**15
  AMOUNT_DECIMALS = 4
  UTF8_BOM = "\xEF\xBB\xBF".b.freeze
  # Ruby reads "24" as the year 24
  FOUR_DIGIT_YEARS = (1000..)

  def initialize(user:, account: nil)
    @user = user
    @family = user.family
    @account = account
  end

  # The import, ready to be published. Uploading a file again gives the import
  # that still waits for it or is running.
  #
  # @raise [ChoiceRequired]
  def create!(content)
    content = content.b.delete_prefix(UTF8_BOM)
    refuse(:unreadable_file, "The file is not a readable CSV file") if content.blank? || content.include?("\0")

    checksum = Digest::SHA256.hexdigest(content)
    unfinished_import(checksum) || Import.transaction { configure!(content, checksum) }
  rescue CSV::MalformedCSVError
    refuse(:unreadable_file, "The file is not a readable CSV file")
  end

  private

    attr_reader :user, :family, :account

    def unfinished_import(checksum)
      family.imports.where(status: %w[importing pending]).order(:status)
        .where(type: "TransactionImport", checksum: checksum, account: account, account_statement_id: nil, import_session_id: nil)
        .find { |import| (import.importing? || import.publishable?) && import.accounts_writable_by?(user) && !creates_forbidden_labels?(import) }
    end

    def configure!(content, checksum)
      import = family.imports.build(type: "TransactionImport", raw_file_str: content, checksum: checksum)
      # Converts the file to UTF-8
      import.validate
      table = assign_columns(import)
      assign_formats(import, table)
      assign_account(import, table)
      import.save!
      import.generate_rows_from_csv
      import.rows.update_all("currency = UPPER(currency)")
      import.reload.sync_mappings
      import.reload

      refuse(:invalid_rows, "Some rows are incomplete or have invalid values") unless import.publishable?
      refuse(:categories_or_tags_unknown, "Guests cannot create categories or tags") if creates_forbidden_labels?(import)
      import
    end

    def creates_forbidden_labels?(import)
      user.guest? && import.creates_categories_or_tags?
    end

    def assign_columns(import)
      import.col_sep, table = Import::SEPARATORS.map(&:last)
        .map { |separator| [ separator, Import.parse_csv_str(import.raw_file_str, col_sep: separator) ] }
        .find { |_, candidate| ([ "date", "amount" ] - columns_of(candidate)).empty? }

      labels = table && columns_of(table).map { |column| COLUMN_LABELS[column] }
      refuse(:columns_unclear, "The columns of the file have to be assigned") if labels.nil? || labels.any?(&:nil?) || labels.uniq.size < labels.size
      refuse(:unreadable_file, "The file has no rows") if table.count.zero?
      refuse(:too_many_rows, "The file has more than #{import.max_row_count} rows") if table.count > import.max_row_count
      refuse(:invalid_rows, "Some rows have more values than the file has columns") if table.any? { |row| row.size > labels.size }

      refuse_edited_export(table)

      import.assign_attributes(labels.zip(table.headers).to_h)
      table
    end

    def columns_of(table)
      table.headers.map { |header| header.to_s.strip.downcase.delete("*").gsub(/[\s-]+/, "_") }
    end

    def exported?(table)
      table.headers.map { |header| header.to_s.strip.downcase } == Family::DataExporter::TRANSACTIONS_CSV_HEADERS
    end

    # An export that lost a column or had one renamed would be read with the
    # sign of the sample.
    def refuse_edited_export(table)
      return if exported?(table)

      columns = columns_of(table)
      follows_sample = columns == SAMPLE_ORDER & columns
      follows_export = columns == EXPORT_ORDER & columns
      has_all_shared_columns = (EXPORT_ORDER - TELLING_COLUMNS - columns).empty?
      marked_as_sample = table.headers.any? { |header| header.to_s.include?("*") }
      could_be_export = !marked_as_sample && follows_export && (!follows_sample || has_all_shared_columns)
      return unless could_be_export || columns.include?("account_name")

      refuse(:columns_unclear, "The file could be a Sure export with changed columns, whose amounts have the opposite sign")
    end

    def assign_formats(import, table)
      if exported?(table)
        refuse_resaved_export(import, table)
        import.assign_attributes(TransactionImport::SURE_EXPORT_SETTINGS)
      else
        import.date_format = only_reading(Family::DATE_FORMATS.map(&:last), values(table, import.date_col_label)) { |value, format| read_date(value, format) } ||
          refuse(:date_format_unclear, "The date format of the file has to be chosen")
        import.number_format = only_reading(Import::NUMBER_FORMATS.keys, values(table, import.amount_col_label)) { |value, format| read_number(value, format) } ||
          refuse(:number_format_unclear, "The number format of the file has to be chosen")
      end

      amounts = values(table, import.amount_col_label).map { |value| read_number(value, import.number_format) }
      refuse(:invalid_rows, "Some amounts are too large or have too many decimals") unless amounts.all? { |amount| storable?(amount) }

      # A blank one would silently get the family's currency
      currencies = import.currency_col_label ? values(table, import.currency_col_label) : []
      refuse(:invalid_rows, "Some rows have no currency") if currencies.any?(&:blank?)
    end

    # A spreadsheet rewrites dates and numbers in its own format, "45.5" as
    # "45,5" and "1.234" as "1234".
    def refuse_resaved_export(import, table)
      dates = values(table, import.date_col_label)
      amounts = values(table, import.amount_col_label)
      refuse(:invalid_rows, "Some rows have no date or amount") if (dates + amounts).any?(&:blank?)

      hint = "A spreadsheet program probably changed them when it saved the export, so upload the original file."
      refuse(:date_format_unclear, "The dates are not written as Sure exports them. #{hint}") unless dates.all? { |date| date.match?(EXPORTED_DATE) }

      are_exported = amounts.all? { |amount| amount.match?(EXPORTED_AMOUNT) }
      has_one_reading = only_reading(Import::NUMBER_FORMATS.keys, amounts) { |value, format| read_number(value, format) }
      refuse(:number_format_unclear, "The amounts are not written as Sure exports them. #{hint}") unless are_exported && has_one_reading
    end

    def storable?(amount)
      amount.abs < AMOUNT_LIMIT && amount == amount.round(AMOUNT_DECIMALS)
    end

    def values(table, label)
      column = table.headers.index(label)
      table.map { |row| row.fields[column].to_s }.uniq
    end

    # The format that can read every value, unless another one reads them
    # differently.
    def only_reading(formats, values)
      refuse(:invalid_rows, "Some rows have no date or amount") if values.any?(&:blank?)

      readings = formats.index_with { |format| values.map { |value| yield(value, format) } }
        .select { |_, reading| reading.all? }
      readings.keys.first if readings.values.uniq.one?
    end

    def read_date(value, format)
      date = Date.strptime(value, format)
      date if FOUR_DIGIT_YEARS.cover?(date.year)
    rescue Date::Error
      nil
    end

    def read_number(value, format)
      separator, delimiter = Import::NUMBER_FORMATS.fetch(format).values_at(:separator, :delimiter)
      group = delimiter == " " ? "[[:space:]]" : Regexp.escape(delimiter)
      decimals = "(?:#{Regexp.escape(separator)}\\d+)?" if separator.present?
      return unless value.match?(/\A-?(?:\d+|\d{1,3}(?:#{group}\d{3})+)#{decimals}\z/)

      ungrouped = value.gsub(/#{group}/, "")
      BigDecimal(separator.present? ? ungrouped.sub(separator, ".") : ungrouped)
    end

    def assign_account(import, table)
      names = import.account_col_label ? values(table, import.account_col_label) : [ "" ]
      return if account.nil? && names.all? { |name| known_account?(name) }

      refuse(:accounts_unclear, "The accounts of the file have to be assigned") if names.many?
      refuse(:account_required, "The file does not name an account you can write to") unless account
      import.account = account
    end

    # Exactly one, as the import finds accounts by name in the whole family.
    def known_account?(name)
      return false if name.blank?

      ids = family.accounts.where(name: name).pluck(:id)
      ids.one? && family.accounts.writable_by(user).exists?(ids.first)
    end

    def refuse(code, message)
      raise ChoiceRequired.new(code, message)
    end
end
