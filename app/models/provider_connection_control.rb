# frozen_string_literal: true

# What a user may do with a bank connection outside of the browser.
class ProviderConnectionControl
  def self.find(family, type:, id:, user:)
    association = SyncSchedule.schedulable_associations.fetch(type.to_s) { raise ActiveRecord::RecordNotFound }
    new(family.public_send(association).find(id), user)
  end

  attr_reader :item

  def initialize(item, user)
    @item = item
    @user = user
  end

  def manageable?
    SyncSchedule.editable_by?(item, @user)
  end

  def can_sync?
    manageable? && item.ready_for_sync_on_request?
  end

  # Wallet data is uploaded by the iPhone, so there is nothing to schedule
  def can_schedule?
    manageable? && !item.is_a?(FinancekitItem)
  end

  def to_h(running_sync:)
    schedule = item.sync_schedule
    {
      can_sync: can_sync?,
      can_cancel: running_sync.present? && running_sync.cancellable_by?(@user),
      can_schedule: can_schedule?,
      sync_interval_minutes: schedule&.interval_minutes,
      next_sync_at: schedule&.next_run_at
    }
  end
end
