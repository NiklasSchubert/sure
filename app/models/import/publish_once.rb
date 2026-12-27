# frozen_string_literal: true

# Publishing for clients that may repeat a request.
module Import::PublishOnce
  extend ActiveSupport::Concern

  PUBLISHABLE_STATUSES = %w[pending failed].freeze

  def awaiting_publish?
    status.in?(PUBLISHABLE_STATUSES)
  end

  # Of several requests only the one that changes the status starts a job.
  # False when the same file is just being imported: neither import would see
  # the transactions of the other.
  def publish_once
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

  private

    def twin_importing?
      return false if checksum.nil?

      family.imports.importing.where.not(id: id)
        .exists?(checksum: checksum, account_id: account_id)
    end
end
