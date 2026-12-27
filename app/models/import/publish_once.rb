# frozen_string_literal: true

# Publishing for clients that may repeat a request.
module Import::PublishOnce
  extend ActiveSupport::Concern

  PUBLISHABLE_STATUSES = %w[pending failed].freeze

  def awaiting_publish?
    status.in?(PUBLISHABLE_STATUSES)
  end

  # Whether its rows can still be read or assigned differently.
  def awaiting_choices?
    saved_before_failing = failed? && (entries.exists? || accounts.exists?)
    awaiting_publish? && !saved_before_failing
  end

  # Of several requests only the one that changes the status starts a job.
  # False when the same file is just being imported: neither import would see
  # the transactions of the other.
  def publish_once
    return finish_saved_run if failed? && !repeatable? && data_committed?

    previous_status = status
    # Leaves alone the inserts that refer to the family
    claimed = family.with_lock("FOR NO KEY UPDATE") do
      return false if twin_importing?

      Import.where(id: id, status: PUBLISHABLE_STATUSES)
        .update_all(status: "importing", error: nil, updated_at: Time.current)
    end
    reload
    publish_later if claimed.positive?
    true
  rescue StandardError
    update_columns(status: previous_status) if claimed&.positive?
    raise
  end

  # Of several requests only one starts a job, so that a late one cannot remove
  # what was published again in the meantime. False when there is nothing to undo.
  def revert_once
    previous_status = nil
    claimed = with_lock do
      previous_status = status
      revertable? && update!(status: :reverting)
    end
    RevertImportJob.perform_later(self) if claimed
    claimed
  rescue StandardError
    update_columns(status: previous_status) if claimed
    raise
  end

  private

    # As Import.reap_stuck! does, since a second run would add everything again.
    def finish_saved_run
      finished = with_lock { failed? && update!(status: :complete, error: nil) }
      family.sync_later if finished
      true
    end

    def twin_importing?
      return false if checksum.nil?

      family.imports.importing.where.not(id: id)
        .exists?(checksum: checksum, account_id: account_id)
    end
end
