# Finds the logo of a website: its own icon first, then what favicon services
# and app stores have for it. Only the domain is sent to them.
class WebsiteLogo::Fetcher
  SIZE = 128
  # Smaller icons look blurred, so they only count when no source has a better one.
  CRISP_WIDTH = 64
  MAX_WIDTH = 4096
  FAVICON_SERVICES = %w[duckduckgo google].freeze
  STORE_COUNTRIES = %w[us].freeze

  Logo = Data.define(:webp, :width)

  def initialize(domain)
    @domain = domain
  end

  # Nil when there is none.
  def webp
    logos = sources.lazy.flat_map { |icons| icons.call.lazy }.filter_map { |icon| logo_from(icon) }

    best_blurred = nil
    logos.each do |logo|
      return logo.webp if logo.width >= CRISP_WIDTH

      best_blurred = [ best_blurred, logo ].compact.max_by(&:width)
    end
    best_blurred&.webp
  end

  private
    def sources
      favicons = FAVICON_SERVICES.map { |service| -> { [ favicon(service) ].compact } }
      [ -> { WebsiteLogo::SiteIcons.new(@domain) }, *favicons, -> { store_icons(app_store) }, -> { store_icons(google_play) } ]
    end

    def favicon(service)
      url = Account::LogoFetcher::FAVICON_SOURCES.fetch(service).call(@domain)
      client.icon(url, key: service, source: service)
    end

    def store_icons(store)
      store.icons.select(&:auto)
    end

    def app_store
      Account::LogoFetcher::AppStore.new(domain: @domain, term:, countries: STORE_COUNTRIES, client:)
    end

    def google_play
      Account::LogoFetcher::GooglePlay.new(domain: @domain, term:, country: STORE_COUNTRIES.first, client:)
    end

    def term
      @domain.split(".").first
    end

    # Drawn anew, so that nothing but the picture is stored and served.
    def logo_from(icon)
      picture = icon.extension == "ico" ? largest_png(icon.body) : icon.body
      return unless picture

      original = Vips::Image.new_from_buffer(picture, "")
      return if [ original.width, original.height ].max > MAX_WIDTH

      thumbnail = Vips::Image.thumbnail_buffer(picture, SIZE, height: SIZE, size: :down)
      Logo.new(webp: thumbnail.write_to_buffer(".webp", Q: 80), width: original.width)
    rescue Vips::Error
      nil
    end

    # Nil when the ICO only holds bitmaps, which libvips cannot read. Only the
    # chosen picture is copied, as thousands of entries may claim the whole file.
    def largest_png(ico)
      count = ico.byteslice(4, 2).unpack1("v")
      entries = Array.new(count) { |index| ico.byteslice(6 + index * 16 + 8, 8).unpack("VV") }
      pngs = entries.select { |_size, offset| ico.byteslice(offset, 4) == "\x89PNG".b }
      size, offset = pngs.max_by { |_size, start| ico.byteslice(start + 16, 4).to_s.unpack1("N").to_i }
      ico.byteslice(offset, size) if offset
    end

    def client
      @client ||= Account::LogoFetcher::Client.new
    end
end
