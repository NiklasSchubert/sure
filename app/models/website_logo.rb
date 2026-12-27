# The logo of a website, stored once for all merchants with that domain.
class WebsiteLogo < ApplicationRecord
  REFRESH_AFTER = 30.days
  RETRY_AFTER = 3.days
  CONTENT_TYPE = "image/webp"

  # No name service outside the network it belongs to knows these.
  LOCAL_TLDS = %w[arpa corp home internal invalid lan local localhost onion].freeze

  has_many :merchants, primary_key: :domain, foreign_key: :website_domain, inverse_of: :website_logo
  has_one_attached :image, dependent: :purge_later

  validates :domain, presence: true

  scope :unused, -> { where.missing(:merchants) }
  scope :due, -> {
    where(checked_at: nil)
      .or(where.not(version: nil).where(checked_at: ..REFRESH_AFTER.ago))
      .or(where(version: nil, checked_at: ..RETRY_AFTER.ago))
  }

  class << self
    # Nil when the website cannot be one on the public internet.
    def domain_from(website_url)
      domain = Account.normalize_institution_domain(website_url)&.delete_suffix(".")
      return unless domain&.match?(Account::LogoFetcher::DOMAIN_FORMAT)

      tld = domain.split(".").last
      domain unless tld.match?(/\A\d+\z/) || tld.in?(LOCAL_TLDS)
    end

    def fetch_later(domain)
      return unless Setting.fetches_merchant_logos?

      logo = find_by(domain:)
      WebsiteLogoFetchJob.perform_paced(domain) if logo.nil? || logo.due?
    end
  end

  def due?
    return true if checked_at.nil?

    checked_at <= (version ? REFRESH_AFTER : RETRY_AFTER).ago
  end

  def refresh
    webp = WebsiteLogo::Fetcher.new(domain).webp
    log_first_miss if webp.nil? && checked_at.nil?

    fetched_version = webp ? Digest::SHA256.hexdigest(webp).first(16) : version
    return update!(checked_at: Time.current) if fetched_version == version

    image.attach(io: StringIO.new(webp), filename: "#{domain}.webp", content_type: CONTENT_TYPE)
    update!(version: fetched_version, checked_at: Time.current)
    # Cached lists go by the merchant's timestamp
    merchants.touch_all
  end

  def url
    Rails.application.routes.url_helpers.website_logo_path(self, v: version) if version
  end

  def data
    image.download if version
  end

  private
    def log_first_miss
      DebugLogEntry.capture(
        category: "merchant_logo",
        level: "info",
        message: "No logo found for a merchant's website",
        source: self.class.name,
        metadata: { domain: }
      )
    end
end
