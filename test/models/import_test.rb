require "test_helper"

class ImportTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "parse_csv_str handles a quoted multi-line header followed by CRLF rows" do
    csv = Import.parse_csv_str("\"Date\nPosted\",Amount\r\n2024-01-01,5\r\n2024-01-02,6\r\n")

    assert_equal [ "Date\nPosted", "Amount" ], csv.headers
    assert_equal [ "5", "6" ], csv.map { |row| row["Amount"] }
  end

  test "parse_csv_str handles mixed LF and CRLF line endings" do
    csv = Import.parse_csv_str("date,amount\n2024-01-01,5\r\n2024-01-02,6\r\n")

    assert_equal [ "date", "amount" ], csv.headers
    assert_equal [ "5", "6" ], csv.map { |row| row["amount"] }
  end

  test "parse_csv_str handles CR-only line endings" do
    csv = Import.parse_csv_str("date,amount\r2024-01-01,5\r")

    assert_equal [ "5" ], csv.map { |row| row["amount"] }
  end

  test "syncing mappings leaves those of other imports alone" do
    foreign = families(:empty).imports.create!(type: "TransactionImport")
    foreign.rows.create!(source_row_number: 1, date: "01/01/2024", amount: 1, currency: "USD", category: "Theirs")
    foreign.sync_mappings
    sibling = families(:dylan_family).imports.create!(type: "TransactionImport")
    sibling.rows.create!(source_row_number: 1, date: "01/01/2024", amount: 1, currency: "USD", category: "Sibling's")
    sibling.sync_mappings

    import = families(:dylan_family).imports.create!(type: "TransactionImport")
    row = import.rows.create!(source_row_number: 1, date: "01/01/2024", amount: 1, currency: "USD", category: "Ours")
    import.sync_mappings
    row.update_and_sync(category: "Changed")

    assert_equal [ "Changed" ], import.mappings.categories.pluck(:key)
    assert_equal [ "Theirs" ], foreign.mappings.categories.pluck(:key)
    assert_equal [ "Sibling's" ], sibling.mappings.categories.pluck(:key)
  end

  test "correcting a row keeps where the other values go" do
    import = configured_import
    import.mappings.categories.find_by!(key: "Food").choose!(mappable_id: categories(:income).id)
    import.mappings.categories.find_by!(key: "Fun").choose!(mappable_id: nil)

    import.reload.rows.ordered.last.update_and_sync(category: "New")

    assert_equal(
      { "Food" => [ categories(:income).id, false ], "Fun" => [ nil, false ], "New" => [ nil, true ] },
      import.mappings.categories.to_h { |mapping| [ mapping.key, [ mapping.mappable_id, mapping.create_when_empty ] ] }
    )
  end

  test "only other columns or formats reset where the values go" do
    import = configured_import
    import.mappings.categories.find_by!(key: "Food").choose!(mappable_id: categories(:income).id)

    import.configure!(category_col_label: "category")
    assert_equal categories(:income), import.mappings.categories.mappable_for("Food")

    import.configure!(signage_convention: "inflows_negative")
    assert_nil import.mappings.categories.mappable_for("Food")
  end

  test "reading the file again does not delete its rows one by one" do
    import = configured_import
    Import::Row.any_instance.expects(:destroy).never

    import.configure!({})

    assert_equal [ 3, 3 ], [ import.rows.count, import.reload.rows_count ]
  end

  test "an undone import that created accounts can be published again" do
    import = families(:dylan_family).imports.create!(type: "MintImport", raw_file_str: MintImport.new.csv_template.to_csv)
    import.configure!({})

    assert_difference("Account.count", 2) { import.publish }
    assert_difference("Account.count", -2) { import.revert }
    import = Import.find(import.id)
    assert_difference("Account.count", 2) { import.publish }
    assert_equal [ "complete", 2 ], [ import.status, import.entries.count ]
  end

  test "the dry run counts the accounts to create" do
    { "TransactionImport" => { transactions: 1, categories: 0, tags: 0 }, "TradeImport" => { transactions: 1 } }.each do |type, others|
      import = families(:dylan_family).imports.create!(type: type)
      import.update_column(:rows_count, 1)
      import.mappings.create!(type: "Import::AccountMapping", key: "Unknown", create_when_empty: true)

      assert_equal others.merge(accounts: 1), import.dry_run
      import.update!(account: accounts(:investment))
      assert_equal others, import.dry_run
    end
  end

  test "publish skips imports in terminal statuses" do
    import = imports(:transaction)
    import.update_columns(status: "complete")

    import.expects(:import!).never

    import.publish

    assert_equal "complete", import.reload.status
  end

  test "publish schedules the catch-up sync for scheduled entries it created" do
    import = imports(:transaction)
    account = accounts(:depository)
    import.define_singleton_method(:import!) do
      account.entries.create!(
        name: "Upcoming bill", date: 3.days.from_now.to_date, amount: 100, currency: "USD",
        entryable: Transaction.new, import: self
      )
    end

    assert_enqueued_jobs 1, only: EntryScheduledSyncJob do
      import.publish
    end

    assert_equal "complete", import.reload.status
  end

  test "publish skips imports that are reverting" do
    import = imports(:transaction)
    import.update_columns(status: "reverting")

    import.expects(:import!).never

    import.publish

    assert_equal "reverting", import.reload.status
  end

  test "clean fails stuck imports but leaves PdfImports to their own reclaim" do
    stuck_csv = imports(:transaction)
    stuck_csv.update_columns(status: "importing", updated_at: 7.hours.ago)

    stuck_pdf = imports(:pdf)
    stuck_pdf.update_columns(status: "importing", updated_at: 7.hours.ago)

    Import.clean

    assert_equal "failed", stuck_csv.reload.status
    assert_equal "importing", stuck_pdf.reload.status
  end

  test "clean leaves session-owned chunks to ImportSession.clean" do
    family = families(:dylan_family)
    session = family.import_sessions.create!(status: "importing")
    chunk = TransactionImport.create!(
      family: family,
      import_session: session,
      sequence: 1,
      checksum: Digest::SHA256.hexdigest("chunk"),
      status: "importing"
    )
    chunk.update_columns(updated_at: 7.hours.ago)

    Import.clean

    assert_equal "importing", chunk.reload.status
  end

  test "clean completes a stuck import whose data already committed" do
    stuck = imports(:transaction)
    stuck.update_columns(status: "importing", updated_at: 7.hours.ago)
    entries(:transaction).update_columns(import_id: stuck.id)

    Import.clean

    stuck.reload
    assert_equal "complete", stuck.status
    assert_nil stuck.error
  end

  test "clean moves a stuck revert to revert_failed" do
    stuck = imports(:transaction)
    stuck.update_columns(status: "reverting", updated_at: 7.hours.ago)

    Import.clean

    assert_equal "revert_failed", stuck.reload.status
  end

  test "PdfImport clean reclaims the AI claim but completes a committed publish" do
    ai_claim = imports(:pdf)
    ai_claim.update_columns(status: "importing", updated_at: 7.hours.ago)

    published = imports(:pdf_processed)
    published.update_columns(status: "importing", updated_at: 7.hours.ago)
    entries(:transaction).update_columns(import_id: published.id)

    PdfImport.clean

    assert_equal "pending", ai_claim.reload.status
    assert_equal "complete", published.reload.status
  end

  test "PdfImport clean moves a stuck revert to revert_failed" do
    stuck = imports(:pdf)
    stuck.update_columns(status: "reverting", updated_at: 7.hours.ago)

    PdfImport.clean

    assert_equal "revert_failed", stuck.reload.status
  end

  test "force_fail! refuses records that have not been idle long enough" do
    import = imports(:transaction)
    import.update_columns(status: "importing", updated_at: 5.minutes.ago)

    assert_not import.force_fail!
    assert_equal "importing", import.reload.status
  end

  test "force_fail! fails a lost import and keeps reverts retryable" do
    lost_import = imports(:transaction)
    lost_import.update_columns(status: "importing", updated_at: 2.hours.ago)

    assert lost_import.force_fail!
    assert_equal "failed", lost_import.reload.status
    assert_equal Import.lost_error_message, lost_import.error

    lost_revert = imports(:trade)
    lost_revert.update_columns(status: "reverting", updated_at: 2.hours.ago)

    assert lost_revert.force_fail!
    assert_equal "revert_failed", lost_revert.reload.status
  end

  test "force_fail! refuses terminal statuses" do
    import = imports(:transaction)
    import.update_columns(status: "complete", updated_at: 2.hours.ago)

    assert_not import.force_fail!
    assert_equal "complete", import.reload.status
  end

  test "force_fail! releases a lost PdfImport claim back to pending" do
    pdf = imports(:pdf)
    pdf.update_columns(status: "importing", updated_at: 2.hours.ago)

    assert pdf.force_fail!
    assert_equal "pending", pdf.reload.status
  end

  # Category/Merchant/Rule imports attach nothing to the import (their records
  # hang off the family), so reap_stuck! leans on the type-specific
  # data_committed? override to tell a committed run from a rolled-back one.
  test "clean completes a stuck CategoryImport whose categories committed" do
    family = families(:dylan_family)
    stuck = CategoryImport.create!(family: family, status: "importing")
    stuck.rows.create!(source_row_number: 1, name: categories(:income).name, currency: "USD")
    stuck.update_columns(updated_at: 7.hours.ago)

    Import.clean

    stuck.reload
    assert_equal "complete", stuck.status
    assert_nil stuck.error
  end

  test "clean fails a stuck CategoryImport whose categories never committed" do
    family = families(:dylan_family)
    stuck = CategoryImport.create!(family: family, status: "importing")
    stuck.rows.create!(source_row_number: 1, name: "Never Committed Category", currency: "USD")
    stuck.update_columns(updated_at: 7.hours.ago)

    Import.clean

    assert_equal "failed", stuck.reload.status
  end

  test "clean completes a stuck MerchantImport whose merchants committed" do
    family = families(:dylan_family)
    stuck = MerchantImport.create!(family: family, status: "importing")
    stuck.rows.create!(source_row_number: 1, name: merchants(:netflix).name, currency: "USD")
    stuck.update_columns(updated_at: 7.hours.ago)

    Import.clean

    assert_equal "complete", stuck.reload.status
  end

  test "clean completes a stuck RuleImport whose named rules committed" do
    family = families(:dylan_family)
    # Skip Rule's own validations — the reaper only asks whether a rule with
    # this name exists in the family, which is the state a committed import
    # leaves behind.
    family.rules.new(resource_type: "transaction", name: "Committed rule").save!(validate: false)
    stuck = RuleImport.create!(family: family, status: "importing")
    stuck.rows.create!(source_row_number: 1, name: "Committed rule", resource_type: "transaction", conditions: "[]", actions: "[]", currency: "USD")
    stuck.update_columns(updated_at: 7.hours.ago)

    Import.clean

    assert_equal "complete", stuck.reload.status
  end

  test "clean fails a stuck RuleImport of only nameless rows (no commit signal)" do
    family = families(:dylan_family)
    stuck = RuleImport.create!(family: family, status: "importing")
    stuck.rows.create!(source_row_number: 1, name: "", resource_type: "transaction", conditions: "[]", actions: "[]", currency: "USD")
    stuck.update_columns(updated_at: 7.hours.ago)

    Import.clean

    assert_equal "failed", stuck.reload.status
  end

  test "CSV-only date formats are not offered as a global family preference" do
    # 2-digit years are ambiguous (see we-promise/sure#1530 and the rejected
    # PR #531), so this format must stay out of Family::DATE_FORMATS and only
    # be offered on the CSV mapping screen, where the user can preview it
    # against their own data.
    assert_empty Import::CSV_ONLY_DATE_FORMATS & Family::DATE_FORMATS
  end

  test "date_format accepts a CSV-only format like DD/MM/YY" do
    import = imports(:transaction)
    import.update!(date_format: "%d/%m/%y")

    assert_equal Date.new(2024, 5, 15), Date.strptime("15/05/24", import.date_format)
  end

  test "parse_csv_str keeps a quote that is part of the value" do
    csv = Import.parse_csv_str("name\nO'Brien\n")

    assert_equal "O'Brien", csv.first["name"]
  end

  test "parse_csv_str preserves a literal leading apostrophe before a formula marker" do
    csv = Import.parse_csv_str("name\n'+44 Taxis\n+44 Taxis\n")

    assert_equal [ "'+44 Taxis", "+44 Taxis" ], csv["name"]
  end

  test "an import is viewable by the family unless its statement is private" do
    member = users(:family_member)
    assert TransactionImport.create!(family: member.family).viewable_by?(member)

    pdf_import = PdfImport.create_from_statement!(statement: statement_on(accounts(:investment)))

    assert pdf_import.viewable_by?(users(:family_admin))
    assert_not pdf_import.viewable_by?(member)
    assert_not pdf_import.viewable_by?(nil)
  end

  test "viewable_by hides an import whose statement the user cannot view" do
    family = families(:dylan_family)
    guest = family.users.create!(first_name: "Guest", last_name: "Viewer", email: "guest-#{SecureRandom.hex(4)}@example.com",
                                 password: "password", role: "guest", onboarded_at: Time.current)
    plain = TransactionImport.create!(family: family)
    plain_on_private_account = TransactionImport.create!(family: family, account: accounts(:investment))
    on_private_account = PdfImport.create_from_statement!(statement: statement_on(accounts(:investment)))
    on_shared_account = PdfImport.create_from_statement!(statement: statement_on(accounts(:depository)))
    unlinked = PdfImport.create_from_statement!(statement: statement_on(nil))
    other_family = TransactionImport.create!(family: families(:empty))
    all = [ plain, plain_on_private_account, on_private_account, on_shared_account, unlinked, other_family ]

    visible = ->(user) { Import.viewable_by(user).where(id: all.map(&:id)).pluck(:id).sort }

    assert_equal [ plain, plain_on_private_account, on_private_account, on_shared_account, unlinked ].map(&:id).sort, visible.(users(:family_admin))
    assert_equal [ plain, plain_on_private_account, on_shared_account, unlinked ].map(&:id).sort, visible.(users(:family_member))
    assert_equal [ plain, plain_on_private_account ].map(&:id).sort, visible.(guest)
    assert_equal [ other_family.id ], visible.(users(:empty))
  end

  test "a statement cannot be deleted while an import carries it, so the import stays private" do
    member = users(:family_member)
    statement = statement_on(accounts(:investment))
    pdf_import = PdfImport.create_from_statement!(statement: statement)
    transaction_import = TransactionImport.create!(family: statement.family, account: accounts(:investment), account_statement: statement)
    pdf_import.destroy!

    assert_not statement.reload.destroy
    assert AccountStatement.exists?(statement.id)
    assert_equal statement.id, transaction_import.reload.account_statement_id
    assert_not Import.viewable_by(member).exists?(transaction_import.id)
  end

  private
    def configured_import
      import = families(:dylan_family).imports.create!(
        type: "TransactionImport", raw_file_str: "date,amount,category\n01/02/2024,1,Food\n01/03/2024,2,Fun\n01/04/2024,3,Other\n"
      )
      import.configure!(date_col_label: "date", amount_col_label: "amount", category_col_label: "category", date_format: "%m/%d/%Y")
      import
    end

    def statement_on(account)
      AccountStatement.create_from_upload!(
        family: families(:dylan_family),
        account: account,
        file: uploaded_file(filename: "statement-#{SecureRandom.hex(4)}.pdf", content_type: "application/pdf",
                            content: file_fixture("imports/sample_bank_statement.pdf").binread + SecureRandom.hex(8))
      )
    end
end
