# frozen_string_literal: true

require "test_helper"

class Api::V1::ImportChangesControllerTest < ActionDispatch::IntegrationTest
  include AccountApiTestHelper

  CHOICES = {
    "date_col_label" => "date", "amount_col_label" => "amount", "date_format" => "%Y-%m-%d",
    "number_format" => "1,234.56", "amount_type_strategy" => "signed_amount", "signage_convention" => "inflows_positive"
  }.freeze

  setup do
    @family = families(:dylan_family)
    @account = accounts(:depository)
    @key = create_api_key(users(:family_admin))
    @import = ready_import
  end

  test "publishes, undoes and deletes an import" do
    overview
    assert_equal [ "TransactionImport", "pending", true, true ], data.values_at("type", "status", "publishable", "supported")
    assert_equal({ "transactions" => 2, "categories" => 1, "tags" => 0 }, data["counts"])
    assert_equal 2, data["preview"]["accounts"].sole["transactions_count"]
    assert_permissions change: true, publish: true, delete: true

    assert_difference("@account.entries.count", 2) { perform_enqueued_jobs(only: ImportJob) { publish } }
    assert_response :accepted
    overview
    assert_equal [ "complete", 2 ], [ data["status"], data["result"]["new_transactions_count"] ]
    assert_permissions revert: true

    assert_no_difference("Entry.count") { discard }
    assert_api_error :conflict, "not_deletable"

    assert_difference("@account.entries.count", -2) { perform_enqueued_jobs(only: RevertImportJob) { revert } }
    assert_response :accepted
    overview
    assert_equal [ "pending", 2 ], data.values_at("status", "transactions_count")

    assert_difference("Import.count", -1) { discard }
    assert_response :no_content
  end

  test "publishes only once" do
    assert_enqueued_jobs(1, only: ImportJob) { 2.times { publish } }
    assert_equal "importing", data["status"]
    assert_permissions
  end

  test "imports accounts and names them in the result" do
    setup = Import::Setup.start!(family: @family, type: "AccountImport", content: "kind,name,balance\nChecking,Imported,10\n")
    setup.configure!("entity_type_col_label" => "kind", "name_col_label" => "name", "amount_col_label" => "balance")
    @import = setup.import
    overview
    assert_equal [ false, nil, nil ], data.values_at("publishable", "preview", "counts")
    publish
    assert_api_error :unprocessable_entity, "not_publishable"

    @import.mappings.sole.choose!(mappable_id: nil, value: "Depository")
    overview
    assert_equal({ "accounts" => 1 }, data["counts"])

    Account.any_instance.stubs(:owner_id).returns(users(:family_admin).id)
    perform_enqueued_jobs(only: ImportJob) { publish }
    assert_equal 1, @import.reload.accounts.count
    overview
    assert_equal "complete", data["status"]
  end

  test "trying again finishes a failed import that saved its data instead of adding it twice" do
    @import = saved_import("MintImport", MintImport.new.csv_template.to_csv)
    @import.update!(status: :failed, error: "Lost")
    overview
    assert_equal [ true, true ], data.values_at("data_committed", "publishable")
    assert_permissions publish: true, delete: true

    assert_no_difference("Entry.count") { perform_enqueued_jobs(only: ImportJob) { publish } }

    assert_response :accepted
    assert_equal [ "complete", nil ], data.values_at("status", "error")
    assert_enqueued_with(job: SyncJob)
  end

  test "trying again runs a failed import that finds what it saved" do
    [ [ "CategoryImport", "name\nFresh\n" ], [ "MerchantImport", "name\nFresh\n" ], [ "RuleImport", rule_file("Fresh") ] ].each do |type, content|
      @import = saved_import(type, content)
      @import.update!(status: :failed)
      assert_no_difference([ "Category.count", "Merchant.count", "Rule.count" ]) do
        assert_enqueued_jobs(1, only: ImportJob) { publish }
        perform_enqueued_jobs(only: ImportJob)
      end
      assert_equal "complete", @import.reload.status, type
    end

    @import = saved_import("RuleImport", rule_file("Fresh", ""))
    @import.update!(status: :failed)
    assert_no_difference("Rule.count") { perform_enqueued_jobs(only: ImportJob) { publish } }
    assert_equal "complete", @import.reload.status
  end

  test "a failed import that saved nothing runs again" do
    @import = saved_import("MintImport", MintImport.new.csv_template.to_csv)
    perform_enqueued_jobs(only: RevertImportJob) { revert }
    @import.update!(status: :failed)

    assert_difference("Entry.count", 2) { perform_enqueued_jobs(only: ImportJob) { publish } }
  end

  test "says what undoing removes, whoever added it" do
    @import = saved_import("MintImport", MintImport.new.csv_template.to_csv)
    @account.entries.first.update!(import: @import)
    created = @import.accounts.first
    created.entries.create!(date: Date.current, amount: 5, currency: "USD", name: "By hand", entryable: Transaction.new)
    kept_count = Entry.count - created.family.entries.where(account: @import.accounts).count - 1

    overview
    assert_equal({ "transactions" => 1, "accounts" => 2, "entries_in_accounts" => 3 }, data["revert_counts"])

    perform_enqueued_jobs(only: RevertImportJob) { revert }
    assert_equal kept_count, Entry.count
    overview
    assert_nil data["revert_counts"]
  end

  test "a repeated undo leaves what was published again" do
    @import.update!(status: :complete)
    late = Import.find(@import.id)

    assert_enqueued_jobs(1, only: RevertImportJob) do
      assert @import.revert_once
      assert_not late.revert_once
    end
    @import.update!(status: :complete)
    RevertImportJob.stubs(:perform_later).raises(IOError)
    assert_raises(IOError) { @import.revert_once }
    assert @import.reload.complete?
  end

  test "keeps accounts to itself that the caller cannot see" do
    hidden = @family.accounts.create!(name: "Secret", balance: 0, currency: "USD", owner: users(:family_admin), accountable: Depository.new)
    hidden.entries.create!(date: "2024-05-15", amount: 45.99, currency: "USD", name: "Coffee", entryable: Transaction.new)
    setup = Import::Setup.start!(family: @family, type: "TransactionImport", content: "date,amount,name,account\n2024-05-15,-45.99,Coffee,From the file\n")
    setup.configure!(CHOICES.merge("name_col_label" => "name", "account_col_label" => "account"))
    @import = setup.import
    @import.mappings.accounts.sole.choose!(mappable_id: hidden.id)

    overview
    assert_equal({ "id" => hidden.id, "name" => "Secret", "hidden" => false, "transactions_count" => 1 }, data["preview"]["accounts"].sole)
    assert_equal 1, data["preview"]["updated_transactions_count"]

    member = create_api_key(users(:family_member))
    overview(key: member)
    assert_equal({ "id" => nil, "name" => "From the file", "hidden" => true, "transactions_count" => 1 }, data["preview"]["accounts"].sole)
    assert_equal [ 0, 0 ], data["preview"].values_at("updated_transactions_count", "doubled_transactions_count")
    assert_equal "From the file", data["preview"]["sample_transactions"].sole["account_name"]
    assert_no_match(/Secret|#{hidden.id}/, response.body)

    @import.update!(account: hidden)
    [ "overview", "setup" ].each do |page|
      get "/api/v1/imports/#{@import.id}/#{page}", headers: api_headers(member)
      assert_response :success
      assert_no_match(/Secret|#{hidden.id}/, response.body)
    end
  end

  test "undoes only a finished import and deletes none that is running" do
    revert
    assert_api_error :conflict, "not_revertable"

    @import.update!(status: :importing)
    assert_no_difference("Import.count") { discard }
    assert_api_error :conflict, "not_deletable"
  end

  test "gives up on a lost job only" do
    @import.update!(status: :importing)
    cancel
    assert_api_error :conflict, "not_cancellable"

    @import.update_columns(updated_at: 2.hours.ago)
    overview
    assert_permissions cancel: true
    cancel
    assert_response :success
    assert_equal "failed", data["status"]
  end

  test "kinds that need the web app are shown, undone and deleted, not published" do
    @import = imports(:sure)
    overview
    assert_equal [ "SureImport", false, false ], data.values_at("type", "supported", "publishable")
    assert_permissions delete: true

    publish
    assert_api_error :unprocessable_entity, "unsupported_type"
    assert_difference("Import.count", -1) { discard }
  end

  test "needs write access to every account of the import" do
    member = key_for_share(@account, "read_only")
    overview(key: member)
    assert_response :success
    assert_permissions change: true
    [ -> { publish(key: member) }, -> { discard(key: member) } ].each do |request|
      request.call
      assert_api_error :forbidden, "forbidden"
    end

    @import.update!(status: :complete)
    revert(key: member)
    assert_api_error :forbidden, "forbidden"
    assert @import.reload.complete?

    member = key_for_share(@account, "full_control")
    assert_enqueued_jobs(1, only: RevertImportJob) { revert(key: member) }
    assert_response :accepted
  end

  test "guests cannot create categories, change configuration or undo what created others' accounts" do
    @account.share_with!(family_guest, permission: "full_control")
    guest = create_api_key(family_guest)

    overview(key: guest)
    assert_permissions change: true, delete: true
    assert_no_enqueued_jobs(only: ImportJob) { publish(key: guest) }
    assert_api_error :forbidden, "forbidden"

    @import.mappings.categories.find_by!(key: "Brand new").choose!(mappable_id: nil)
    assert_enqueued_jobs(1, only: ImportJob) { publish(key: guest) }

    @import.update!(status: :complete)
    accounts(:credit_card).update!(import: @import)
    revert(key: guest)
    assert_api_error :forbidden, "forbidden"

    @import = @family.imports.create!(type: "CategoryImport")
    overview(key: guest)
    assert_permissions
    [ -> { publish(key: guest) }, -> { revert(key: guest) }, -> { cancel(key: guest) }, -> { discard(key: guest) } ].each do |request|
      request.call
      assert_api_error :forbidden, "forbidden"
    end
  end

  test "an import from a statement follows the rights to the statement" do
    statement = AccountStatement.create_from_upload!(
      family: @family, account: @account, file: uploaded_file(filename: "statement.pdf", content_type: "application/pdf", content: "%PDF-1.4 statement")
    )
    @import = @family.imports.create!(type: "PdfImport", account_statement: statement)

    member = key_for_share(@account, "read_only")
    overview(key: member)
    assert_permissions
    discard(key: member)
    assert_api_error :forbidden, "forbidden"

    @account.account_shares.where(user: users(:family_member)).destroy_all
    overview(key: member)
    assert_api_error :not_found, "record_not_found"
  end

  test "other families, read-only keys and missing keys are refused" do
    outsider = create_api_key(users(:empty))
    reader = create_api_key(users(:family_admin), "read", source: "mobile")

    overview(key: reader)
    assert_response :success
    overview(key: outsider)
    assert_api_error :not_found, "record_not_found"
    %i[publish revert cancel discard].each do |action|
      send(action, key: outsider)
      assert_api_error :not_found, "record_not_found"
      send(action, key: reader)
      assert_api_error :forbidden, "insufficient_scope"
    end
    delete "/api/v1/imports/#{@import.id}"
    assert_response :unauthorized
  end

  private

    def saved_import(type, content)
      setup = Import::Setup.start!(family: @family, type: type, content: content)
      setup.configure!({})
      setup.import.publish
      assert_equal "complete", setup.import.status, setup.import.error
      setup.import
    end

    def rule_file(*names)
      CSV.generate do |file|
        file << %w[name resource_type active effective_date conditions actions]
        names.each { |name| file << [ name, "transaction", "true", "", "[]", '[{"action_type":"auto_categorize"}]' ] }
      end
    end

    def ready_import
      setup = Import::Setup.start!(
        family: @family, type: "TransactionImport", account: @account,
        content: "date,amount,category\n2024-05-15,-45.99,Brand new\n2024-05-17,1500.00,\n"
      )
      setup.configure!(CHOICES.merge("category_col_label" => "category"))
      setup.import
    end

    def assert_permissions(**granted)
      none = { change: false, publish: false, revert: false, delete: false, cancel: false }
      assert_equal none.merge(granted).stringify_keys, data["permissions"]
    end

    def overview(key: @key)
      get "/api/v1/imports/#{@import.id}/overview", headers: api_headers(key)
    end

    %i[publish revert cancel].each do |action|
      define_method(action) do |key: @key|
        post "/api/v1/imports/#{@import.id}/#{action}", headers: api_headers(key)
      end
    end

    def discard(key: @key)
      delete "/api/v1/imports/#{@import.id}", headers: api_headers(key)
    end

    def data
      JSON.parse(response.body)["data"]
    end
end
