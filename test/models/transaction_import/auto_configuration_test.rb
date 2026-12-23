# frozen_string_literal: true

require "test_helper"

class TransactionImport::AutoConfigurationTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = accounts(:depository)
  end

  test "sets up a file with the columns of the sample" do
    import = configure(<<~CSV, account: @account)
      date*,amount*,name,currency,category,tags,notes
      2024-05-15,-45.99,Grocery Store,USD,#{categories(:food_and_drink).name},new tag|other tag,Monthly
      2024-05-16,1500.00,Salary,USD,Brand new,,
    CSV

    assert import.persisted? && import.pending? && import.publishable?
    assert_equal @account, import.account
    groceries, salary = import.rows_ordered.to_a
    assert_equal [ "2024-05-15", 45.99, "Monthly" ], [ groceries.date_iso, groceries.signed_amount, groceries.notes ]
    assert_equal [ "2024-05-16", -1500 ], [ salary.date_iso, salary.signed_amount ]
    assert_equal categories(:food_and_drink), import.mappings.categories.mappable_for(groceries.category)
    assert_equal [ "Brand new" ], import.mappings.categories.creational.pluck(:key)
  end

  test "keeps the sign of a Sure export and finds its accounts by name" do
    import = configure(<<~CSV)
      \uFEFFdate,account_name,amount,name,category,tags,notes,currency
      2024-05-06,#{@account.name},45.5,Bäcker,,,,USD
      2024-05-07,#{accounts(:credit_card).name},-20.125,Refund,,,,USD
    CSV

    assert_nil import.account
    assert_equal [ 45.5.to_d, -20.125.to_d ], import.rows_ordered.map(&:signed_amount)
    assert_equal [ @account, accounts(:credit_card) ], import.rows_ordered.map { |row| import.mappings.accounts.mappable_for(row.account) }
    assert_equal "Bäcker", import.rows_ordered.first.name
  end

  EXPORT = "date;account_name;amount;name;category;tags;notes;currency\n"

  # German spreadsheets rewrite an export like this
  { "45,5" => "45,5", "quoted 45,50" => '"45,50"', "quoted 1.234,50" => '"1.234,50"', "(45.50)" => "(45.50)",
    "1234 without decimals" => "1234", "1.234 alone" => "1.234", "a date" => "12. Mai", "an exponent" => "1.5E+03" }.each do |description, amount|
    test "refuses an export whose amount became #{description}" do
      assert_refused :number_format_unclear, "#{EXPORT}2024-05-06;#{@account.name};#{amount};x;;;;USD\n"
      comma_separated = "#{EXPORT.tr(";", ",")}2024-05-06,#{@account.name},#{%("#{amount.delete('"')}")},x,,,,USD\n"
      assert_refused :number_format_unclear, comma_separated
    end
  end

  test "refuses an export if only one amount was changed" do
    assert_refused :number_format_unclear, "#{EXPORT}2024-05-06;#{@account.name};45.5;x;;;;USD\n2024-05-07;#{@account.name};1234;x;;;;USD\n"
  end

  %w[06.05.2024 2024/05/06 2024-5-6].each do |date|
    test "refuses an export whose date became #{date}" do
      assert_refused :date_format_unclear, "#{EXPORT}#{date};#{@account.name};45.5;x;;;;USD\n"
    end
  end

  test "reads what the exporter writes" do
    @account.entries.destroy_all
    amounts = [ "0.0001", "-1234567.5", "100000000000000", "1.234", "0" ]
    amounts.each { |amount| @account.entries.create!(name: "Entry", date: "2024-05-06", amount: amount, currency: "USD", entryable: Transaction.new) }
    csv = Zip::File.open_buffer(Family::DataExporter.new(@family).generate_export).read("transactions.csv")
    own_rows = CSV.parse(csv, headers: true).select { |row| row["account_name"] == @account.name }
    file = CSV.generate(force_quotes: true) { |out| out << own_rows.first.headers; own_rows.each { |row| out << row.fields } }

    assert_equal amounts.map(&:to_d).sort, configure(file).rows.map(&:signed_amount).sort
  end

  # Taking the amounts for those of the sample would turn their sign around
  Family::DataExporter::TRANSACTIONS_CSV_HEADERS.excluding("date", "amount").each do |header|
    test "refuses an export without #{header}" do
      headers = Family::DataExporter::TRANSACTIONS_CSV_HEADERS - [ header ]
      row = { "date" => "2024-05-06", "account_name" => @account.name, "amount" => "45.5", "currency" => "USD" }.values_at(*headers)
      assert_refused :columns_unclear, "#{headers.join(",")}\n#{row.join(",")}\n", account: @account
    end
  end

  [ "date,account,amount,name,category,tags,notes,currency", "date,amount,name,category,tags,notes", "date,account,amount",
    "date,amount,name,currency,category,tags,account_name,notes", "date*,account_name,amount*,name,category,tags,notes,currency",
    "date,Account name,amount" ].each do |headers|
    test "refuses #{headers}, which could come from an export" do
      row = headers.split(",").map { |header| { "date" => "2024-05-06", "amount" => "45.5", "currency" => "USD" }[header.delete("*")] }
      assert_refused :columns_unclear, "#{headers}\n#{row.join(",")}\n", account: @account
    end
  end

  [ "date,amount,name,currency,category,tags,account,notes", "date*,amount*,name,category,tags,notes", "date,amount,name,category", "name,date,amount" ].each do |headers|
    test "reads #{headers} as the sample" do
      row = headers.split(",").map { |header| { "date" => "2024-05-06", "amount" => "45.5", "currency" => "USD" }[header.delete("*")] }
      assert_equal [ -45.5.to_d ], configure("#{headers}\n#{row.join(",")}\n", account: @account).rows.map(&:signed_amount)
    end
  end

  test "writes currencies as the app stores them" do
    assert_equal %w[EUR], configure("date,amount,currency\n2024-05-15,1.50,eur\n", account: @account).rows.map(&:currency)
  end

  test "reads European files" do
    import = configure("Date;Amount;Name\n31.12.2024;-1.234,50;Müller\n01.12.2024;3,5;Lohn\n".encode("Windows-1252"), account: @account)

    assert_equal [ 1234.5.to_d, -3.5.to_d ], import.rows_ordered.map(&:signed_amount)
    assert_equal [ "2024-12-31", "2024-12-01" ], import.rows_ordered.map(&:date_iso)
    assert_equal "Müller", import.rows_ordered.first.name
  end

  test "reads quoted fields between semicolons" do
    import = configure(%("date";"amount";"name"\n"2024-05-15";"1,5";"a; ""b"", c"\n), account: @account)

    assert_equal [ [ -1.5.to_d, %(a; "b", c) ] ], import.rows.map { |row| [ row.signed_amount, row.name ] }
  end

  {
    "an unknown column" => [ :columns_unclear, "date,amount,balance\n2024-05-15,1.50,3\n" ],
    "no amount" => [ :columns_unclear, "date,name\n2024-05-15,Shop\n" ],
    "two account columns" => [ :columns_unclear, "date,amount,account,account_name\n2024-05-15,1.50,a,b\n" ],
    "a header alone" => [ :unreadable_file, "date,amount\n" ],
    "binary content" => [ :unreadable_file, "PK\x00\x01" ],
    "nothing" => [ :unreadable_file, "  \n" ],
    "day and month interchangeable" => [ :date_format_unclear, "date,amount\n01/02/2024,1.50\n" ],
    "two-digit years" => [ :date_format_unclear, "date,amount\n31.12.24,1.50\n" ],
    "mixed date formats" => [ :date_format_unclear, "date,amount\n2024-05-15,1.50\n15.05.2024,1.50\n" ],
    "thousands or decimals" => [ :number_format_unclear, "date;amount\n2024-05-15;1,234\n" ],
    "a currency sign" => [ :number_format_unclear, "date,amount\n2024-05-15,$1.50\n" ],
    "a missing amount" => [ :invalid_rows, "date,amount\n2024-05-15,1.50\n2024-05-16,\n" ],
    "a missing currency" => [ :invalid_rows, "date,amount,currency\n2024-05-15,1.50,\n" ],
    "an unknown currency" => [ :invalid_rows, "date,amount,currency\n2024-05-15,1.50,ABC\n" ],
    "a date in the future" => [ :invalid_rows, "date,amount\n2999-05-15,1.50\n" ],
    "an amount too large to store" => [ :invalid_rows, "date,amount\n2024-05-15,-1000000000000000.00\n" ],
    "an amount that would be rounded" => [ :invalid_rows, "date,amount\n2024-05-15,1.23456\n" ],
    "an unquoted decimal comma" => [ :invalid_rows, "date,amount\n2024-05-15,1\n2024-05-15,1,50\n" ],
    "several accounts" => [ :accounts_unclear, "date,amount,account\n2024-05-15,1.50,One\n2024-05-15,1.50,Two\n" ]
  }.each do |description, (code, content)|
    test "refuses #{description} and stores nothing" do
      assert_refused(code, content, account: @account)
    end
  end

  test "asks for an account when the file names none it knows" do
    assert_refused :account_required, "date,amount\n2024-05-15,1.50\n"

    named = "date,amount,account\n2024-05-15,1.50,Unknown\n"
    assert_refused :account_required, named
    assert_equal @account, configure(named, account: @account).account
  end

  test "only finds accounts by a name that is clear and writable" do
    file = "date,amount,account\n2024-05-15,1.50,#{@account.name}\n"
    member = users(:family_member)
    @account.account_shares.where(user: member).destroy_all
    @account.share_with!(member, permission: "read_only")
    assert_refused :account_required, file, user: member

    accounts(:credit_card).update!(name: @account.name)
    assert_refused :account_required, file
  end

  test "refuses files with too many rows" do
    TransactionImport.any_instance.stubs(:max_row_count).returns(1)
    assert_refused :too_many_rows, "date,amount\n2024-05-15,1.50\n2024-05-16,1.50\n", account: @account
  end

  test "guests cannot bring new categories or tags" do
    @account.share_with!(family_guest, permission: "full_control")

    assert_refused :categories_or_tags_unknown, "date,amount,category\n2024-05-15,1.50,Brand new\n", user: family_guest, account: @account
    assert configure("date,amount\n2024-05-15,1.50\n", user: family_guest, account: @account).publishable?
  end

  test "the same file gives the import that still waits" do
    file = "date,amount\n2024-05-15,1.50\n"
    first = configure(file, account: @account)

    assert_no_difference("Import.count") { assert_equal first, configure(file, account: @account) }
    assert_not_equal first, configure(file, account: accounts(:credit_card))

    first.update!(status: :importing)
    assert_no_difference("Import.count") { assert_equal first, configure(file, account: @account) }

    first.update!(status: :complete)
    assert_not_equal first, configure(file, account: @account)
  end

  private

    def configure(content, user: @user, account: nil)
      TransactionImport::AutoConfiguration.new(user: user, account: account).create!(content)
    end

    def assert_refused(code, content, **options)
      assert_no_difference [ "Import.count", "Import::Row.count", "Import::Mapping.count" ] do
        error = assert_raises(TransactionImport::AutoConfiguration::ChoiceRequired) { configure(content, **options) }
        assert_equal code, error.code
      end
    end
end
