# HTTP for addresses that a user typed or a foreign site redirects to. It only
# reaches public hosts: every address of the host is checked, on each redirect
# again, and the connection goes to the address that was checked, so that a
# second DNS answer cannot lead into the server's own network.
class WebsiteLogo::PublicClient < Account::LogoFetcher::Client
  Page = Data.define(:url, :body)

  CONNECT_TIMEOUT = 5
  READ_TIMEOUT = 5
  # For one request in total, as a slow site may send a byte at a time.
  REQUEST_TIMEOUT = 10
  # For all requests of a client together, redirects included.
  TIME_LIMIT = 30
  MAX_HEAD = 64.kilobytes
  PORTS = [ 80, 443 ].freeze
  # The only IPv6 range handed out for the public internet.
  GLOBAL_UNICAST_IPV6 = IPAddr.new("2000::/3")
  # Asking for it ourselves also keeps Net::HTTP from inflating an answer, which
  # could turn a small one into a huge one.
  HEADERS = {
    "User-Agent" => "Mozilla/5.0 (compatible; LogoFetcher/1.0)",
    "Accept" => "*/*",
    "Accept-Encoding" => "identity"
  }.freeze
  FAILURES = [
    URI::Error, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError,
    Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Net::ProtocolError, BodyTooLarge
  ].freeze

  # Net::HTTP reads the head of an answer without a limit.
  module LimitedConnection
    attr_accessor :max_received

    private
      def on_connect
        super
        @socket.extend(LimitedSocket)
        @socket.remaining = max_received
      end
  end

  module LimitedSocket
    attr_accessor :remaining

    private
      def rbuf_fill
        size_before = rbuf_size
        super
        self.remaining -= rbuf_size - size_before
        raise Account::LogoFetcher::Client::BodyTooLarge if remaining.negative?
      end
  end

  def initialize(time_limit: TIME_LIMIT)
    @deadline = now + time_limit
  end

  def get(url, max_bytes: MAX_BODY)
    page(url, max_bytes:)&.body
  end

  def page(url, max_bytes: MAX_BODY, redirects_left: MAX_REDIRECTS)
    uri = URI.parse(url)
    time_left = @deadline - now
    return unless allowed?(uri) && time_left.positive?

    response, body = Timeout.timeout([ time_left, REQUEST_TIMEOUT ].min) { request(uri, max_bytes) }
    case response
    when Net::HTTPOK
      Page.new(url:, body:)
    when Net::HTTPRedirection
      return if redirects_left.zero? || response["location"].blank?

      page(URI.join(url, response["location"]).to_s, max_bytes:, redirects_left: redirects_left - 1)
    end
  rescue *FAILURES => e
    Rails.logger.info("Website logo request failed: host=#{uri&.host} error=#{e.class}")
    nil
  end

  private
    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def allowed?(uri)
      uri.is_a?(URI::HTTP) && uri.hostname.present? && uri.userinfo.nil? && uri.port.in?(PORTS)
    end

    def request(uri, max_bytes)
      address = public_address(uri.hostname)
      return unless address

      body = +"".b
      http = connection_to(uri, address)
      http.extend(LimitedConnection)
      http.max_received = max_bytes + MAX_HEAD
      response = http.start do
        http.request(Net::HTTP::Get.new(uri, HEADERS)) do |answer|
          # Leaves the block for good, as Net::HTTP would read the body otherwise
          return [ answer, nil ] unless answer.is_a?(Net::HTTPOK)

          answer.read_body do |chunk|
            raise BodyTooLarge if body.bytesize + chunk.bytesize > max_bytes

            body << chunk
          end
        end
      end
      [ response, body ]
    end

    # A proxy resolves the host of a plain http request itself, past the check.
    # For https it is told the checked address.
    def connection_to(uri, address)
      is_https = uri.scheme == "https"
      Net::HTTP.new(uri.hostname, uri.port, is_https ? :ENV : nil).tap do |http|
        http.ipaddr = address
        http.use_ssl = is_https
        http.open_timeout = CONNECT_TIMEOUT
        http.read_timeout = READ_TIMEOUT
        http.max_retries = 0
      end
    end

    # Nil when any of the host's addresses is not public. IPv4 first, as many
    # containers have no route for IPv6.
    def public_address(host)
      addresses = Addrinfo.getaddrinfo(host, nil, nil, :STREAM).map(&:ip_address).uniq
      return unless addresses.all? { |address| public?(address) }

      addresses.min_by { |address| address.include?(":") ? 1 : 0 }
    end

    def public?(address)
      return false unless NetworkAddress.public?(address)

      ip = NetworkAddress.embedded_ipv4(IPAddr.new(address))
      ip.ipv4? || GLOBAL_UNICAST_IPV6.include?(ip)
    end
end
