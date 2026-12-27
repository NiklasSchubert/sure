# frozen_string_literal: true

# The steps between uploading a CSV file and publishing its import, for clients
# that ask them one by one: which column holds what, how it is written, what is
# wrong with a row and where its values go.
class Import::Setup
  class Refused < StandardError
    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end
  end

  Column = Data.define(:name, :samples, :date_formats, :distinct_values)
  Field = Data.define(:name, :required)

  # The columns each type asks for, those it cannot do without first.
  COLUMNS = {
    "TransactionImport" => { required: %w[date amount], optional: %w[name currency account category tags notes] },
    "TradeImport" => { required: %w[date ticker qty price], optional: %w[currency exchange_operating_mic account name] },
    "AccountImport" => { required: %w[name amount], optional: %w[entity_type currency date] },
    "MintImport" => { required: %w[date amount], optional: %w[name currency account category tags] },
    "ActualImport" => { required: %w[date amount], optional: %w[name account category notes] },
    "YnabImport" => { required: %w[date], optional: %w[name account category notes] },
    "CategoryImport" => { required: [], optional: [] },
    "RuleImport" => { required: [], optional: [] },
    "MerchantImport" => { required: [], optional: [] }
  }.freeze
  TYPES = COLUMNS.keys.freeze
  COLUMN_LABELS = COLUMNS.values.flat_map { |columns| columns.values.flatten }.uniq.map { |name| "#{name}_col_label" }.freeze
  FORMATS = {
    "TransactionImport" => %w[rows_to_skip date_format number_format amount_type_strategy signage_convention],
    "TradeImport" => %w[date_format number_format signage_convention],
    "AccountImport" => %w[date_format number_format],
    "MintImport" => %w[date_format number_format signage_convention],
    "ActualImport" => %w[date_format signage_convention],
    "YnabImport" => %w[date_format]
  }.freeze
  ACCOUNT_TYPES = %w[TransactionImport TradeImport].freeze
  SHORT_YEAR_TYPES = %w[TransactionImport AccountImport].freeze
  AMOUNT_TYPE_CHOICES = %w[entity_type_col_label amount_type_identifier_value amount_type_inflow_value].freeze
  EDITABLE_ROW_FIELDS = %i[
    account date qty ticker price amount currency name category tags entity_type notes
    category_color category_parent category_icon
  ].freeze

  SAMPLED_ROWS = 200
  SAMPLES_PER_COLUMN = 3
  MAX_DISTINCT_VALUES = 50
  UTF8_BOM = "\xEF\xBB\xBF".b.freeze

  attr_reader :import

  class << self
    # Stores the file as an import that waits for its choices.
    #
    # @raise [Refused]
    def start!(family:, type:, content:, account: nil, col_sep: nil)
      content = content.b.delete_prefix(UTF8_BOM)
      refuse_unreadable if content.blank? || content.include?("\0")

      Import.transaction do
        # Some types preset their columns once they are created
        import = family.imports.create!(type: type, account: account, date_format: family.date_format)
        import.raw_file_str = content
        # Converts the file to UTF-8
        import.validate
        import.col_sep = col_sep.presence || likely_separator(import.raw_file_str)
        refuse_unreadable unless Import.readable_csv?(import.raw_file_str, col_sep: import.col_sep)

        import.preset_for_uploaded_csv
        import.save!
        new(import)
      end
    end

    def refuse_unreadable
      raise Refused.new("unreadable_file", "The file is not a CSV file with a header and at least one row")
    end

    private

      def likely_separator(content)
        header = Import.normalize_line_endings(content).strip.lines.first.to_s
        Import::SEPARATORS.map(&:last).max_by { |separator| header.count(separator) }
      end
  end

  def self.supports?(import)
    TYPES.include?(import.type) && import.account_statement_id.nil? && import.import_session_id.nil?
  end

  def initialize(import)
    @import = import
  end

  def column_fields
    columns = COLUMNS.fetch(import.type)
    required, optional = columns.values_at(:required, :optional)
    fields = required.map { |name| Field.new(name: name, required: true) } + optional.map { |name| Field.new(name: name, required: false) }
    import.account ? fields.reject { |field| field.name == "account" } : fields
  end

  def formats
    FORMATS.fetch(import.type, [])
  end

  def date_formats
    SHORT_YEAR_TYPES.include?(import.type) ? Family::DATE_FORMATS + Import::CSV_ONLY_DATE_FORMATS : Family::DATE_FORMATS
  end

  def file_rows_count
    import.csv_rows.count
  end

  # What the file holds, column by column, so that people recognize them.
  def file_columns
    @file_columns ||= headers.map do |header|
      values = import.csv_rows.map { |row| row[header].to_s }
      samples = values.first(SAMPLED_ROWS).compact_blank.uniq.first(SAMPLES_PER_COLUMN)
      distinct_values = values.uniq
      Column.new(
        name: header,
        samples: samples,
        date_formats: fitting_date_formats(samples),
        distinct_values: distinct_values.size <= MAX_DISTINCT_VALUES ? distinct_values : nil
      )
    end
  end

  # The last finished import of the same kind, whose choices can be taken over.
  def template
    @template ||= import.suggested_template
  end

  # Reads the same file in another way. The choices stay until they are made
  # again.
  #
  # @raise [Refused]
  def read_file_again!(col_sep:, rows_to_skip:)
    refuse("validation_failed", "The separator must be a comma or a semicolon") unless Import::SEPARATORS.map(&:last).include?(col_sep)
    refuse("validation_failed", "This kind of import skips no lines") unless rows_to_skip.zero? || formats.include?("rows_to_skip")

    content = import.raw_file_str.lines.drop(rows_to_skip).join
    self.class.refuse_unreadable unless Import.readable_csv?(content, col_sep: col_sep)

    import.assign_attributes(col_sep: col_sep, rows_to_skip: rows_to_skip)
    import.preset_for_uploaded_csv if import.col_sep_changed?
    import.save!
  end

  # Reads the rows with these choices, which replaces corrected rows.
  #
  # @raise [Refused]
  def configure!(choices)
    attributes = permitted_choices(choices)
    refuse_unknown_columns(attributes)
    refuse_missing_choices(attributes)
    refuse_unknown_formats(attributes)
    refuse("too_many_rows", "The file has more than #{import.max_row_count} rows") if file_rows_count > import.max_row_count

    Import.transaction do
      import.configure!(attributes)
      clear_misread_rows
    end
  rescue ActiveRecord::RecordInvalid
    refuse_headers
    raise
  end

  def configuration
    names = label_names + formats + (formats.include?("amount_type_strategy") ? AMOUNT_TYPE_CHOICES : [])
    names.uniq.index_with { |name| import[name].presence }
  end

  # The fields of a row and whether they can be corrected.
  def row_fields
    import.column_keys.map { |name| { name: name, editable: editable_row_fields.include?(name) } }
  end

  def editable_row_fields
    EDITABLE_ROW_FIELDS & import.column_keys
  end

  # What assigns the values of the rows to the family's records.
  def mapping_steps(user)
    import.mapping_steps.map { |mapping_class| Import::Setup::MappingStep.new(import: import, mapping_class: mapping_class, user: user) }
  end

  def invalid_rows
    @invalid_rows ||= import.rows_ordered.reject(&:valid?)
  end

  # Whether the file has more values in this row than columns, so that they may
  # stand in the wrong ones.
  def misread?(row)
    misread_row_numbers.include?(row.source_row_number)
  end

  # Leaves a row out, until the rows are read from the file again.
  def leave_out!(row)
    Import.transaction do
      row.destroy!
      import.reload.sync_mappings
    end
  end

  private

    def headers
      import.csv_headers.compact_blank.uniq
    end

    # Makes people look at these rows, as nothing can be imported without the
    # required values.
    def clear_misread_rows
      cleared = import.required_column_keys.index_with("")
      import.rows.where(source_row_number: misread_row_numbers.to_a).update_all(cleared) if misread_row_numbers.any?
    end

    def misread_row_numbers
      @misread_row_numbers ||= begin
        # Rules put their split JSON together again
        rows = import.is_a?(RuleImport) ? [] : import.csv_rows.each.with_index(1)
        rows.filter_map { |row, number| number if row.fields.drop(header_size).any?(&:present?) }.to_set
      end
    end

    # The headers of a row do not tell a blank one from a value without any
    def header_size
      @header_size ||= begin
        content = import.raw_file_str.lines.drop(import.rows_to_skip.to_i).join
        header = CSV.new(Import.normalize_line_endings(content).strip, col_sep: import.col_sep, liberal_parsing: true).shift
        header.size
      end
    end

    def label_names
      column_fields.map { |field| "#{field.name}_col_label" }
    end

    def permitted_choices(choices)
      names = label_names + formats - %w[rows_to_skip]
      names += AMOUNT_TYPE_CHOICES if choices["amount_type_strategy"] == "custom_column"
      choices.slice(*names).transform_values(&:to_s)
    end

    def refuse_unknown_columns(attributes)
      unknown = attributes.select { |name, _| name.end_with?("_col_label") }.values.compact_blank - headers
      refuse("validation_failed", "The file has no column #{unknown.to_sentence}") if unknown.any?
    end

    def refuse_missing_choices(attributes)
      needed = column_fields.select(&:required).map { |field| "#{field.name}_col_label" }
      needed += formats - %w[rows_to_skip signage_convention date_format]
      needed << "date_format" if formats.include?("date_format") && attributes["date_col_label"].present?
      needed += attributes["amount_type_strategy"] == "custom_column" ? AMOUNT_TYPE_CHOICES : formats & %w[signage_convention]

      missing = needed.select { |name| attributes.fetch(name) { import[name] }.blank? }
      refuse("validation_failed", "#{missing.to_sentence} must be chosen") if missing.any?
    end

    # Categories and merchants have no choice of columns that could help.
    def refuse_headers
      header_errors = { missing_columns: "missing_columns", duplicate_columns: "duplicate_columns", duplicate_headers: "duplicate_columns" }
      error = import.errors.find { |candidate| header_errors.key?(candidate.type) }
      refuse(header_errors.fetch(error.type), error.full_message) if error
    end

    # The model checks the other formats itself.
    def refuse_unknown_formats(attributes)
      known = { "date_format" => date_formats.map(&:last), "amount_type_inflow_value" => Import::SIGNAGE_CONVENTIONS }
      unknown = known.find { |name, values| attributes[name].present? && values.exclude?(attributes[name]) }
      refuse("validation_failed", "#{unknown.first} is not supported") if unknown
    end

    def fitting_date_formats(samples)
      return [] if samples.empty?

      date_formats.map(&:last).select do |format|
        samples.all? do |sample|
          parsed = import.try_parse_date_sample(sample, format: format)
          parsed && Import.reasonable_date_range.cover?(Date.iso8601(parsed))
        end
      end
    end

    def refuse(code, message)
      raise Refused.new(code, message)
    end
end
