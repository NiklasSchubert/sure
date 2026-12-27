# The icons a website names in its start page, most promising first.
class WebsiteLogo::SiteIcons
  include Enumerable

  MAX_ICONS = 4
  TOUCH_ICON_RELS = %w[apple-touch-icon apple-touch-icon-precomposed].freeze
  # What a touch icon measures unless its link says otherwise
  TOUCH_ICON_SIZE = 180

  def initialize(domain, client: WebsiteLogo::PublicClient.new)
    @domain = domain
    @client = client
  end

  def each
    urls.each do |url|
      icon = @client.icon(url, key: "site", source: "site")
      yield icon if icon
    end
  end

  private
    def urls
      start_page = @client.page("https://#{@domain}/") || @client.page("https://www.#{@domain}/")
      return [] unless start_page

      named = icon_links(start_page.body).sort_by { |_href, size| -size }.map(&:first)
      [ *named, "/apple-touch-icon.png", "/favicon.ico" ]
        .filter_map { |href| absolute_url(start_page.url, href) }
        .uniq
        .first(MAX_ICONS)
    end

    # Pairs of address and width
    def icon_links(html)
      Nokogiri::HTML(html).css("link[rel][href]").filter_map do |link|
        rels = link["rel"].downcase.split
        is_touch_icon = rels.intersect?(TOUCH_ICON_RELS)
        next unless is_touch_icon || rels.include?("icon")
        next if link["type"].to_s.include?("svg") || link["href"].match?(/\.svg\b/i)

        declared_size = link["sizes"].to_s[/\d+/].to_i
        [ link["href"], declared_size.zero? && is_touch_icon ? TOUCH_ICON_SIZE : declared_size ]
      end
    end

    def absolute_url(base, href)
      URI.join(base, href.strip).to_s
    rescue URI::Error
      nil
    end
end
