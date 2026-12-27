module Merchant::Logoable
  extend ActiveSupport::Concern

  included do
    belongs_to :website_logo, primary_key: :domain, foreign_key: :website_domain, inverse_of: :merchants, optional: true

    before_save :set_website_domain, if: :website_url_changed?
    after_commit -> { WebsiteLogo.fetch_later(website_domain) }, on: %i[create update],
      if: -> { saved_change_to_website_domain? && website_domain.present? }

    scope :with_logos, -> { with_attached_logo.includes(:website_logo) }
  end

  # What the web shows, first one wins: an uploaded logo, one from the bank
  # connection, the stored logo of the website, one that ships with Sure, and
  # Brandfetch's, whose terms only allow showing it straight from there.
  def display_logo_url
    uploaded_logo_url || delivered_logo_url || website_logo&.url || BrandLogo.url_for(self) || brandfetch_url
  end

  def uploaded_logo_url
    return unless logo.attached? && logo.blob.persisted?

    Rails.application.routes.url_helpers.rails_representation_path(logo.variant(:small), only_path: true)
  end

  def delivered_logo_url
    self[:logo_url].presence unless generated_logo_url?
  end

  def brandfetch_url
    Setting.transform_brand_fetch_url(self[:logo_url]) if generated_logo_url?
  end

  def set_website_domain
    self.website_domain = WebsiteLogo.domain_from(website_url)
  end

  private
    def generated_logo_url?
      self[:logo_url].to_s.match?(Setting::BRAND_FETCH_URL_PATTERN)
    end
end
