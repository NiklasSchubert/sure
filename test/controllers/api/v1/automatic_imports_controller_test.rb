# frozen_string_literal: true

require "test_helper"

class Api::V1::AutomaticImportsControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  FILE = <<~CSV
    date,amount,name,category,tags
    2024-05-15,-45.99,Grocery Store,Brand new,first|second
    2024-05-17,1500.00,Salary,,
  CSV

  setup do
    @family = families(:dylan_family)
    @account = accounts(:depository)
    @key = create_api_key(users(:family_admin))
  end

  test "stores a file and shows what it will import" do
    assert_no_difference([ "Entry.count", "Category.count", "Tag.count" ]) { upload }

    assert_response :created
    assert data["publishable"]
    assert_equal [ "pending", 2 ], data.values_at("status", "transactions_count")
    preview = data["preview"]
    assert_equal [ "2024-05-15", "2024-05-17" ], preview.values_at("start_date", "end_date")
    assert_equal({ "amount" => "1500.0", "currency" => "USD", "formatted" => "$1,500.00" }, preview["totals"].sole["income"])
    assert_equal "45.99", preview["totals"].sole.dig("expenses", "amount")
    assert_equal [ { "id" => @account.id, "name" => @account.name, "hidden" => false, "transactions_count" => 2 } ], preview["accounts"]
    assert_equal [ [ "Brand new" ], [ "first", "second" ] ], preview.values_at("new_categories", "new_tags")
    groceries, salary = preview["sample_transactions"]
    assert_equal [ false, "Grocery Store", "Brand new" ], groceries.values_at("income", "name", "category_name")
    assert_equal [ true, nil ], salary.values_at("income", "category_name")
  end

  test "amounts follow the currency of the account and of the file" do
    { "JPY" => "¥1,500", "KWD" => "1,500.000", "HUF" => "1" }.each do |currency, formatted|
      account = @family.accounts.create!(name: "In #{currency}", owner: users(:family_admin), balance: 0, currency: currency, accountable: Depository.new)
      upload(account: account)

      income = data["preview"]["totals"].sole["income"]
      assert_equal [ "1500.0", currency ], income.values_at("amount", "currency")
      assert_includes income["formatted"], formatted
    end

    upload("date,amount,currency\n2024-05-15,-1.50,EUR\n2024-05-15,-2.50,USD\n")
    assert_equal %w[EUR USD], data["preview"]["totals"].map { |total| total.dig("expenses", "currency") }.sort
  end

  test "publishes once and shows the result" do
    upload
    id = data["id"]

    assert_enqueued_jobs(1, only: ImportJob) { 2.times { publish(id) } }
    assert_response :accepted
    assert_equal [ "importing", false, nil, nil ], data.values_at("status", "publishable", "preview", "result")

    assert_difference("Entry.count", 2) { perform_enqueued_jobs(only: ImportJob) }
    show(id)
    assert_equal "complete", data["status"]
    assert_equal({ "new_transactions_count" => 2, "start_date" => "2024-05-15", "account_ids" => [ @account.id ] }, data["result"])

    assert_no_enqueued_jobs(only: ImportJob) { publish(id) }
    assert_equal "complete", data["status"]
  end

  test "does not import the same file twice at once" do
    upload
    first = Import.find(data["id"])
    twin = first.dup
    twin.update!(rows_count: 0)
    twin.generate_rows_from_csv
    twin.sync_mappings

    assert_enqueued_jobs(1, only: ImportJob) do
      publish(first.id)
      publish(twin.id)
    end
    assert_api_error :conflict, "already_importing"
    assert twin.reload.pending?

    assert_no_difference("Import.count") { upload }
    assert_equal [ first.id, "importing", nil ], data.values_at("id", "status", "preview")

    perform_enqueued_jobs(only: ImportJob)
    assert_no_difference("Entry.count") { perform_enqueued_jobs(only: ImportJob) { publish(twin.id) } }
    assert twin.reload.complete?
  end

  test "tells which transactions are updated and which are doubled" do
    create = ->(name, amount, **attributes) do
      @account.entries.create!(name: name, date: "2024-05-15", amount: amount, currency: "USD", entryable: Transaction.new, **attributes)
    end
    create.call("Manual", 1)
    create.call("Bank text", 2, external_id: "bank-1", source: "plaid")
    create.call("Whole", 7).split!([ { name: "Part", amount: 3, category_id: nil }, { name: "Rest", amount: 4, category_id: nil } ])
    file = "date,amount,name\n2024-05-15,-1.00,Manual\n2024-05-15,-2.00,Shop\n2024-05-15,-2.00,Shop\n2024-05-15,-3.00,Part\n2024-05-16,-2.00,Shop\n"

    upload(file)
    assert_equal [ 1, 2 ], data["preview"].values_at("updated_transactions_count", "doubled_transactions_count")

    assert_difference("Entry.count", 4) { perform_enqueued_jobs(only: ImportJob) { publish(data["id"]) } }
    upload(file)
    assert_equal [ 5, 0 ], data["preview"].values_at("updated_transactions_count", "doubled_transactions_count")
  end

  test "tells whether a failed import saved its transactions" do
    upload
    id = data["id"]
    assert_not data["data_committed"]

    Family.any_instance.stubs(:sync_later).raises("No queue")
    perform_enqueued_jobs(only: ImportJob) { publish(id) }
    show(id)
    assert_equal [ "failed", true, true ], data.values_at("status", "data_committed", "publishable")
    assert_equal [ 2, [ @account.id ] ], data["result"].values_at("new_transactions_count", "account_ids")

    Import.find(id).entries.destroy_all
    show(id)
    assert_equal [ "failed", false, nil ], data.values_at("status", "data_committed", "result")
  end

  test "a category left unassigned on the web is not shown" do
    upload
    import = Import.find(data["id"])
    import.mappings.categories.find_by!(key: "Brand new").update!(create_when_empty: false)

    show(import.id)

    assert_equal [ nil, nil ], data["preview"]["sample_transactions"].pluck("category_name")
  end

  test "a failed import can be published again" do
    upload
    import = Import.find(data["id"])
    import.update!(status: :failed, error: "Out of luck")
    show(import.id)
    assert_equal [ "failed", "Out of luck", true ], data.values_at("status", "error", "publishable")

    assert_enqueued_jobs(1, only: ImportJob) { publish(import.id) }
    assert_equal [ "importing", nil ], data.values_at("status", "error")
  end

  test "an import that could not be queued can be published again" do
    upload
    ImportJob.stubs(:perform_later).raises(Redis::CannotConnectError)

    id = data["id"]
    assert_raises(Redis::CannotConnectError) { publish(id) }

    assert Import.find(id).pending?
  end

  test "refuses to publish what needs choices" do
    import = @family.imports.create!(type: "TransactionImport")
    show(import.id)
    assert_equal [ false, nil ], data.values_at("publishable", "preview")

    publish(import.id)
    assert_api_error :unprocessable_entity, "not_publishable"
    assert import.reload.pending?
  end

  test "discards an import before it is published, not afterwards" do
    upload
    import = Import.find(data["id"])
    import.update!(status: :complete)
    assert_no_difference("Import.count") { discard(import.id) }
    assert_api_error :conflict, "already_published"

    import.update!(status: :failed)
    entries(:transaction).update!(import: import)
    assert_no_difference("Import.count") { discard(import.id) }
    assert_api_error :conflict, "already_published"

    entries(:transaction).update!(import: nil)
    assert_difference("Import.count", -1) { discard(import.id) }
    assert_response :no_content
  end

  test "refuses unsuitable files" do
    post "/api/v1/automatic_imports", params: {}, headers: api_headers(@key)
    assert_api_error :unprocessable_entity, "validation_failed"

    upload("%PDF-", content_type: "application/pdf")
    assert_api_error :unprocessable_entity, "invalid_file_type"

    upload("date,sum\n2024-05-15,1\n")
    assert_api_error :unprocessable_entity, "columns_unclear"

    Import.stubs(:max_csv_size).returns(10)
    upload
    assert_api_error :unprocessable_entity, "file_too_large"
  end

  test "needs write access to the account" do
    outside_account = families(:empty).accounts.create!(name: "Other family", balance: 0, currency: "USD", accountable: Depository.new)
    assert_no_difference "Import.count" do
      upload(account: outside_account)
      assert_api_error :not_found, "not_found"

      upload(key: key_for_share(@account, "read_write"))
      assert_api_error :forbidden, "forbidden"
    end

    upload
    import = Import.find(data["id"])
    key = key_for_share(@account, "read_only")
    publish(import.id, key: key)
    assert_api_error :forbidden, "forbidden"
    discard(import.id, key: key)
    assert_api_error :forbidden, "forbidden"
    assert import.reload.pending?
  end

  test "guests cannot publish new categories" do
    upload
    @account.share_with!(family_guest, permission: "full_control")

    assert_no_enqueued_jobs(only: ImportJob) { publish(data["id"], key: create_api_key(family_guest)) }
    assert_api_error :forbidden, "forbidden"
  end

  test "other families, other kinds of import and unknown ids are not found" do
    upload
    id = data["id"]
    outsider = create_api_key(users(:empty))
    [ [ id, outsider ], [ imports(:trade).id, @key ], [ "not-a-uuid", @key ] ].each do |import_id, key|
      %i[show publish discard].each do |action|
        send(action, import_id, key: key)
        assert_api_error :not_found, "record_not_found"
      end
    end
  end

  test "read-only and missing keys are refused" do
    upload
    id = data["id"]
    key = create_api_key(users(:family_admin), "read", source: "mobile")

    show(id, key: key)
    assert_response :success
    [ -> { upload(key: key) }, -> { publish(id, key: key) }, -> { discard(id, key: key) } ].each do |request|
      assert_no_difference("Import.count", &request)
      assert_api_error :forbidden, "insufficient_scope"
    end

    get "/api/v1/automatic_imports/#{id}"
    assert_response :unauthorized
  end

  private

    def upload(content = FILE, account: @account, key: @key, content_type: "text/csv")
      file = uploaded_file(filename: "import.csv", content_type: content_type, content: content)
      post "/api/v1/automatic_imports", params: { file: file, account_id: account.id }, headers: api_headers(key)
    end

    def show(id, key: @key)
      get "/api/v1/automatic_imports/#{id}", headers: api_headers(key)
    end

    def publish(id, key: @key)
      post "/api/v1/automatic_imports/#{id}/publish", headers: api_headers(key)
    end

    def discard(id, key: @key)
      delete "/api/v1/automatic_imports/#{id}", headers: api_headers(key)
    end

    def data
      JSON.parse(response.body)["data"]
    end
end
