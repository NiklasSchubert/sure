# Syncs a family while its user is present, so that the fetches do not count
# against the banks' cap on unattended ones. Clients may ask as often as they
# like: a request soon after the last sync starts nothing.
class EnableBankingItem::PresenceSync
  MIN_INTERVAL = 30.minutes
  MIN_FORCED_INTERVAL = 2.minutes

  attr_reader :family, :presence

  def initialize(family, presence:, forced: false)
    @family = family
    @presence = presence
    @forced = forced
  end

  # Why no sync can run as user-present, or nil when one can. Syncing anyway
  # would use up the banks' unattended fetches.
  def unavailable_reason
    return "no_public_ip" unless presence.public_ip?

    items = family.enable_banking_items.syncable.to_a
    return "no_enable_banking_connection" if items.empty?

    "psu_headers_unsatisfiable" unless items.all? { |item| presence.satisfies?(item) }
  end

  def fresh?
    last_sync_age.present? && last_sync_age < min_interval
  end

  # @return [ActiveSupport::Duration, nil] nil when none ran within MIN_INTERVAL
  def last_sync_age
    return @last_sync_age if defined?(@last_sync_age)

    started_at = Rails.cache.read(started_at_key)
    @last_sync_age = started_at && (Time.current.to_f - started_at).seconds
  end

  # Until the next unforced sync may start.
  def retry_after
    return MIN_INTERVAL unless last_sync_age

    [ MIN_INTERVAL - last_sync_age, 0.seconds ].max
  end

  # The presence comes first, for the job to find it; the start time last, so
  # that a failed enqueue does not use up the interval.
  def start
    presence.remember_for(family)
    sync = enqueue_sync
    Rails.cache.write(started_at_key, Time.current.to_f, expires_in: MIN_INTERVAL)
    @last_sync_age = 0.seconds
    sync
  end

  private

    # The job is enqueued after the sync is committed. Left pending, a sync
    # without a job would be reused by the next request, which then enqueues nothing.
    def enqueue_sync
      attempted_at = Time.current
      family.sync_later
    rescue StandardError
      family.syncs.pending.where(created_at: attempted_at..).update_all(status: "stale")
      raise
    end

    def min_interval
      @forced ? MIN_FORCED_INTERVAL : MIN_INTERVAL
    end

    def started_at_key
      "enable_banking_presence_sync_started_at/#{family.id}"
    end
end
