class WebsiteLogoFetchJob < ApplicationJob
  include PacedLogoFetch

  queue_as :low_priority

  PACE_KEY = "website_logo_fetch_pace"
  # Each fetch asks the iTunes Search API once, which leaves the account logos
  # the nine requests a minute they may make of its 20.
  SPACING = 30.seconds

  def perform(domain)
    return unless Setting.fetches_merchant_logos?

    logo = WebsiteLogo.find_or_create_by!(domain:)
    logo.refresh if logo.due?
  end
end
