# Nightly: fetches the logos that merchants still lack or that have aged, and
# deletes those of websites no merchant has anymore.
class WebsiteLogoBackfillJob < ApplicationJob
  queue_as :scheduled

  # Spread over about 8 hours, so a run is done before the next one starts.
  BATCH_SIZE = 1_000

  def perform(batch_size: BATCH_SIZE)
    set_missing_domains
    WebsiteLogo.unused.find_each(&:destroy)
    return unless Setting.fetches_merchant_logos?

    missing = Merchant.where.not(website_domain: nil).where.missing(:website_logo).distinct.limit(batch_size).pluck(:website_domain)
    aged = WebsiteLogo.due.order(WebsiteLogo.arel_table[:checked_at].asc.nulls_first).limit(batch_size - missing.size).pluck(:domain)
    (missing + aged).each { |domain| WebsiteLogoFetchJob.perform_paced(domain) }
  end

  private
    # Of merchants that had their website before there were stored logos.
    def set_missing_domains
      Merchant.where(website_domain: nil).where.not(website_url: [ nil, "" ]).find_each do |merchant|
        merchant.set_website_domain
        merchant.update_columns(website_domain: merchant.website_domain) if merchant.website_domain
      end
    end
end
