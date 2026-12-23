require "test_helper"

class Transfer::UnlinkerTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @family = families(:dylan_family)
    @source = @family.accounts.create!(name: "Source", owner: users(:family_admin), balance: 1000, currency: "USD", accountable: Depository.new)
    @destination = @family.accounts.create!(name: "Destination", owner: users(:family_admin), balance: 0, currency: "USD", accountable: Depository.new)
    @transfer = Transfer::Creator.new(
      family: @family, source_account_id: @source.id, destination_account_id: @destination.id,
      date: Date.current, amount: 100, destination_fee_amount: 2
    ).create
  end

  test "keeps both transactions as ordinary ones and deletes the fee" do
    legs = [ @transfer.outflow_transaction, @transfer.inflow_transaction ]
    fee = @transfer.fee_transactions.sole

    unlinker_for(users(:family_admin)).unlink!

    assert_not Transfer.exists?(@transfer.id)
    assert_equal %w[standard standard], legs.map { |transaction| transaction.reload.kind }
    assert_not Transaction.exists?(fee.id)
  end

  test "recalculates only the account whose fee is gone" do
    Sync.where(syncable: [ @source, @destination ]).delete_all

    assert_enqueued_jobs 1, only: SyncJob do
      unlinker_for(users(:family_admin)).unlink!
    end

    assert_equal @destination, Sync.find_by!(syncable: [ @source, @destination ]).syncable
  end

  test "a sync that still counts the fee is followed by a full one" do
    Sync.where(syncable: [ @source, @destination ]).delete_all
    running = @destination.syncs.create!(status: "syncing")

    unlinker_for(users(:family_admin)).unlink!

    assert running.reload.full_resync_requested
    assert_equal 0, @source.syncs.count
  end

  test "rejecting recalculates the account whose fee is gone, too" do
    Sync.where(syncable: [ @source, @destination ]).delete_all

    unlinker_for(users(:family_admin)).reject!

    assert RejectedTransfer.exists?(inflow_transaction_id: @transfer.inflow_transaction_id)
    assert_equal [ Date.current ], @destination.syncs.pluck(:window_start_date)
  end

  test "checks a side the user can write to, or the account of a fee they cannot delete" do
    member = users(:family_member)
    AccountShare.where(account: [ @source, @destination ]).delete_all
    AccountShare.create!(account: @source, user: member, permission: "full_control")

    assert_equal @destination, unlinker_for(member).permission_account, "the fee sits there"

    @transfer.fee_transactions.sole.destroy!
    assert_equal @source, unlinker_for(member).permission_account
  end

  private
    def unlinker_for(user)
      Transfer::Unlinker.new(Transfer.find(@transfer.id), user: user)
    end
end
