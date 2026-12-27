# frozen_string_literal: true

require "test_helper"

class Api::V1::ImportSetupsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  BANK_FILE = <<~CSV
    Buchungstag;Betrag;Empfänger;Art
    03.04.2024;-1.234,50;Bakery;Lastschrift
    05.04.2024;20,00;Employer;Gutschrift
  CSV
  BANK_CHOICES = {
    date_col_label: "Buchungstag", amount_col_label: "Betrag", name_col_label: "Empfänger", category_col_label: "",
    date_format: "%d.%m.%Y", number_format: "1.234,56", amount_type_strategy: "signed_amount", signage_convention: "inflows_positive"
  }.freeze

  setup do
    @family = families(:dylan_family)
    @account = accounts(:depository)
    @key = create_api_key(users(:family_admin))
  end

  test "stores a file and shows its columns with samples" do
    assert_no_enqueued_jobs(only: ImportJob) { upload("\xEF\xBB\xBF".b + BANK_FILE.b) }

    assert_response :created
    assert_equal [ "TransactionImport", "pending", true ], data.values_at("type", "status", "changeable")
    assert_equal({ "id" => @account.id, "name" => @account.name }, data["account"])
    assert_equal [ ";", 0, 2 ], data["file"].values_at("col_sep", "rows_to_skip", "rows_count")
    assert_equal %w[Buchungstag Betrag Empfänger Art], data["file"]["columns"].pluck("name")
    day = data["file"]["columns"].first
    assert_equal [ "03.04.2024", "05.04.2024" ], day["samples"]
    assert_equal [ "%d.%m.%Y" ], day["date_formats"]
    assert_equal %w[Lastschrift Gutschrift], data["file"]["columns"].last["distinct_values"]
    assert_equal %w[date amount], data["columns"].select { |column| column["required"] }.pluck("name")
    assert_not_includes data["columns"].pluck("name"), "account"
    assert_equal 0, data["rows_count"]
    assert_nil data["template"]
  end

  test "reads the rows with the chosen columns and formats" do
    upload

    configure

    assert_response :success
    assert_equal [ 2, 0 ], data.values_at("rows_count", "invalid_rows_count")
    assert_equal BANK_CHOICES.except(:category_col_label).stringify_keys, data["configuration"].compact_blank.except("rows_to_skip")
    assert_equal [ BigDecimal("1234.5"), BigDecimal("-20") ], import.rows.ordered.map(&:signed_amount)
    assert import.publishable?
  end

  test "a column can tell income from spending" do
    upload(BANK_FILE.sub("-1.234,50", "1.234,50"))

    configure(
      amount_type_strategy: "custom_column", entity_type_col_label: "Art",
      amount_type_identifier_value: "Gutschrift", amount_type_inflow_value: "inflows_positive"
    )

    assert_response :success
    assert_equal [ BigDecimal("1234.5"), BigDecimal("-20") ], import.rows.ordered.map(&:signed_amount)
  end

  test "refuses choices that do not fit the file" do
    upload

    [
      { date_col_label: "" }, { amount_col_label: "Sum" }, { date_format: "%H" }, { number_format: "12.34.56" }, { signage_convention: "both" },
      { amount_type_strategy: "custom_column" },
      { amount_type_strategy: "custom_column", entity_type_col_label: "Art", amount_type_identifier_value: "Gutschrift", amount_type_inflow_value: "in" }
    ].each do |choices|
      configure(**choices)
      assert_api_error :unprocessable_entity, "validation_failed"
    end

    TransactionImport.any_instance.stubs(:max_row_count).returns(1)
    configure
    assert_api_error :unprocessable_entity, "too_many_rows"
    assert_empty import.rows
  end

  test "skips lines above the header and takes another separator" do
    upload("Statement, April\n#{BANK_FILE}")

    change_file(rows_to_skip: 1, col_sep: ";")
    assert_response :success
    assert_equal %w[Buchungstag Betrag Empfänger Art], data["file"]["columns"].pluck("name")
    assert_equal [ ";", 1, 2 ], data["file"].values_at("col_sep", "rows_to_skip", "rows_count")

    [ { rows_to_skip: -1 }, { rows_to_skip: "some" }, { col_sep: "|" } ].each do |choices|
      change_file(**choices)
      assert_api_error :unprocessable_entity, "validation_failed"
    end
    change_file(rows_to_skip: 50)
    assert_api_error :unprocessable_entity, "unreadable_file"
    assert_equal [ ";", 1 ], [ import.col_sep, import.rows_to_skip ]
  end

  test "takes over the choices of the last import of the kind" do
    upload
    use_template
    assert_api_error :unprocessable_entity, "no_template"

    earlier = import
    configure
    earlier.update!(status: :complete)
    upload
    assert data["template"]["created_at"].present?

    use_template
    assert_response :success
    assert_equal [ "Buchungstag", "1.234,56" ], data["configuration"].values_at("date_col_label", "number_format")
    assert_not_equal earlier.id, data["id"]
  end

  test "sets up each kind of import the web configures the same way" do
    {
      "TradeImport" => [ "day,symbol,count,cost\n2024-05-15,AAPL,10,150\n", { date_col_label: "day", ticker_col_label: "symbol", qty_col_label: "count", price_col_label: "cost", date_format: "%Y-%m-%d", number_format: "1,234.56", signage_convention: "inflows_positive" }, %w[accounts] ],
      "AccountImport" => [ "kind,title,sum\nChecking,Main,10\n", { entity_type_col_label: "kind", name_col_label: "title", amount_col_label: "sum" }, %w[account_types] ],
      "MintImport" => [ MintImport.new.csv_template.to_csv, {}, %w[categories tags accounts] ],
      "ActualImport" => [ ActualImport.new.csv_template.to_csv, {}, %w[categories accounts] ],
      "YnabImport" => [ YnabImport.new.csv_template.to_csv, {}, %w[categories accounts] ],
      "CategoryImport" => [ CategoryImport.new.csv_template.to_csv, {}, [] ],
      "RuleImport" => [ RuleImport.new.csv_template.to_csv, {}, [] ],
      "MerchantImport" => [ MerchantImport.new.csv_template.to_csv, {}, [] ]
    }.each do |type, (content, choices, steps)|
      upload(content, type: type, account: nil)
      assert_response :created, type
      patch "/api/v1/imports/#{data["id"]}/setup", params: choices, headers: api_headers(@key), as: :json

      assert_response :success, "#{type}: #{response.body}"
      assert_equal [ type, 0 ], data.values_at("type", "invalid_rows_count")
      assert_predicate data["rows_count"], :positive?, type
      assert_equal steps, data["mapping_steps"].pluck("name"), type
    end
  end

  test "offers the choices the web offers for each kind" do
    Import::Setup::TYPES.each do |type|
      fields = Rails.root.join("app/views/import/configurations/_#{type.underscore}.html.erb").read.scan(/form\.(?:select|number_field) :(\w+)/).flatten.uniq
      setup = Import::Setup.new(@family.imports.build(type: type))

      assert_equal fields.sort, setup.configuration.keys.sort, type
    end
  end

  test "says which headers a file without choices needs" do
    %w[CategoryImport MerchantImport].each do |type|
      upload("title,color\nFood,#fff\n", type: type)
      patch "/api/v1/imports/#{@id}/setup", headers: api_headers(@key), as: :json
      assert_api_error :unprocessable_entity, "missing_columns"
      assert_includes response.body, "name"
    end
    upload("name,name\nFood,#fff\n", type: "MerchantImport")
    patch "/api/v1/imports/#{@id}/setup", headers: api_headers(@key), as: :json
    assert_api_error :unprocessable_entity, "duplicate_columns"
  end

  test "reads balances in the chosen number format" do
    upload("name;sum\nMain;1.234,56\n", type: "AccountImport")
    patch "/api/v1/imports/#{@id}/setup", params: { name_col_label: "name", amount_col_label: "sum", number_format: "1.234,56" }, headers: api_headers(@key), as: :json

    assert_equal "1234.56", import.rows.sole.amount
  end

  test "changes nothing once a failed import saved its data" do
    upload
    configure
    @account.entries.first.update!(import: import)
    import.update!(status: :failed)

    configure
    assert_api_error :conflict, "already_published"
    show
    assert_not data["changeable"]
  end

  test "refuses files and kinds it cannot take" do
    assert_no_difference("Import.count") do
      %w[MonarchImport QifImport SureImport PdfImport Nonsense].each do |type|
        upload(type: type)
        assert_api_error :unprocessable_entity, "unsupported_type"
      end
      [ "only a header\n", "", "a,b\n\0,1\n" ].each do |content|
        upload(content)
        assert_api_error :unprocessable_entity, "unreadable_file"
      end
      upload("%PDF-", content_type: "application/pdf")
      assert_api_error :unprocessable_entity, "invalid_file_type"
      post "/api/v1/import_setups", params: { type: "TransactionImport" }, headers: api_headers(@key)
      assert_api_error :unprocessable_entity, "validation_failed"
      Import.stubs(:max_csv_size).returns(10)
      upload
      assert_api_error :unprocessable_entity, "file_too_large"
    end

    get "/api/v1/imports/#{imports(:sure).id}/setup", headers: api_headers(@key)
    assert_api_error :unprocessable_entity, "unsupported_type"
  end

  test "changes nothing once the import is published" do
    upload
    configure
    import.update!(status: :importing)

    [ -> { configure }, -> { change_file(rows_to_skip: 1) }, -> { use_template } ].each do |request|
      assert_no_changes(-> { import.attributes }, &request)
      assert_api_error :conflict, "already_published"
    end
    show
    assert_not data["changeable"]
  end

  test "needs write access to the account" do
    assert_no_difference("Import.count") do
      upload(key: key_for_share(@account, "read_only"))
      assert_api_error :forbidden, "forbidden"
      upload(account: accounts(:other_asset), key: create_api_key(users(:family_member)))
      assert_api_error :not_found, "not_found"
    end
  end

  test "guests set up transactions but not the family's configuration" do
    @account.share_with!(family_guest, permission: "full_control")
    guest = create_api_key(family_guest)
    upload(key: guest)
    assert_response :created
    configure(key: guest)
    assert_response :success

    %w[CategoryImport MerchantImport RuleImport].each do |type|
      upload(type: type, key: guest)
      assert_api_error :forbidden, "forbidden"
    end

    categories = @family.imports.create!(type: "CategoryImport", raw_file_str: CategoryImport.new.csv_template.to_csv)
    get "/api/v1/imports/#{categories.id}/setup", headers: api_headers(guest)
    assert_not data["changeable"]
    patch "/api/v1/imports/#{categories.id}/setup", headers: api_headers(guest), as: :json
    assert_api_error :forbidden, "forbidden"
  end

  test "says which kinds of import are open to the caller" do
    family_configuration = %w[CategoryImport MerchantImport RuleImport]
    { family_admin: [], family_member: [], nil => family_configuration }.each do |name, refused|
      user = name ? users(name) : family_guest
      get "/api/v1/import_setups", headers: api_headers(create_api_key(user, "read", source: "mobile"))

      assert_response :success
      assert_equal Import::Setup::TYPES, data.pluck("type")
      assert_equal refused.sort, data.reject { |kind| kind["allowed"] }.pluck("type").sort
    end

    get "/api/v1/import_setups"
    assert_response :unauthorized
  end

  test "other families, read-only keys and missing keys are refused" do
    upload
    outsider = create_api_key(users(:empty))
    reader = create_api_key(users(:family_admin), "read", source: "mobile")

    [ ->(key) { show(key: key) }, ->(key) { configure(key: key) }, ->(key) { change_file(key: key) }, ->(key) { use_template(key: key) } ].each_with_index do |request, index|
      request.call(outsider)
      assert_api_error :not_found, "record_not_found"
      request.call(reader)
      index.zero? ? assert_response(:success) : assert_api_error(:forbidden, "insufficient_scope")
    end
    upload(key: reader)
    assert_api_error :forbidden, "insufficient_scope"
    get "/api/v1/imports/#{@id}/setup"
    assert_response :unauthorized
  end

  private

    def upload(content = BANK_FILE, type: "TransactionImport", account: @account, key: @key, content_type: "text/csv")
      file = uploaded_file(filename: "import.csv", content_type: content_type, content: content)
      post "/api/v1/import_setups", params: { file: file, type: type, account_id: account&.id }.compact, headers: api_headers(key)
      @id = data["id"] if response.created?
    end

    def show(key: @key)
      get "/api/v1/imports/#{@id}/setup", headers: api_headers(key)
    end

    def configure(key: @key, **choices)
      patch "/api/v1/imports/#{@id}/setup", params: BANK_CHOICES.merge(choices), headers: api_headers(key), as: :json
    end

    def change_file(key: @key, **choices)
      patch "/api/v1/imports/#{@id}/setup/file", params: choices, headers: api_headers(key), as: :json
    end

    def use_template(key: @key)
      post "/api/v1/imports/#{@id}/setup/template", headers: api_headers(key)
    end

    def import
      Import.find(@id)
    end

    def data
      JSON.parse(response.body)["data"]
    end
end
