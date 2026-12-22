require "test_helper"

class EnableBankingItem::PresenceSyncTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  setup do
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    @family = families(:dylan_family)
    @presence = EnableBankingItem::PsuPresence.new(ip: "81.2.3.4", user_agent: "ExampleClient/1.0")
  end

  test "the presence is stored before the sync is enqueued" do
    presence_at_enqueue = nil
    @family.stubs(:sync_later).with { presence_at_enqueue = EnableBankingItem::PsuPresence.find(@family.id) }

    presence_sync.start

    assert_equal @presence.headers, presence_at_enqueue&.headers
  end

  test "a failed enqueue does not use up the interval, and the next request enqueues" do
    SyncJob.queue_adapter.stubs(:enqueue).raises("queue unavailable")
    assert_raises(RuntimeError) { presence_sync.start }
    assert_not presence_sync.fresh?

    SyncJob.queue_adapter.unstub(:enqueue)
    assert_enqueued_with(job: SyncJob) { presence_sync.start }
    assert presence_sync.fresh?
  end

  test "a failed request leaves a sync that was already running alone" do
    running = @family.syncs.create!(created_at: 1.minute.ago)
    @family.stubs(:sync_later).raises("database unavailable")

    assert_raises(RuntimeError) { presence_sync.start }
    assert running.reload.pending?
  end

  private

    def presence_sync
      EnableBankingItem::PresenceSync.new(@family, presence: @presence)
    end
end
