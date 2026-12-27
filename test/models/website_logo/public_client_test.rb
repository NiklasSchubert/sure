require "test_helper"

class WebsiteLogo::PublicClientTest < ActiveSupport::TestCase
  PUBLIC_IP = "93.184.216.34"

  setup do
    @client = WebsiteLogo::PublicClient.new
    resolve "shop.example", PUBLIC_IP
  end

  test "connects to the address it checked" do
    stub_request(:get, "https://shop.example/").to_return(body: "hello")
    Net::HTTP.any_instance.expects(:ipaddr=).with(PUBLIC_IP).once

    assert_equal "hello", @client.get("https://shop.example/")
  end

  [
    "10.0.0.5", "172.16.0.1", "192.168.1.1", "127.0.0.1", "0.0.0.0", "169.254.169.254", "100.100.100.200",
    "192.0.0.1", "198.18.0.1", "224.0.0.1", "255.255.255.255",
    "::1", "::", "fe80::1", "fd00:ec2::254", "fec0::1", "ff02::1", "::ffff:127.0.0.1", "::ffff:10.0.0.1",
    "64:ff9b::7f00:1", "2002:7f00:1::"
  ].each do |address|
    test "never connects to a host at #{address}" do
      resolve "inside.example", address

      assert_nil @client.get("https://inside.example/")
      assert_not_requested :get, /inside/
    end
  end

  test "refuses a host with one public and one private address" do
    resolve "mixed.example", PUBLIC_IP, "10.0.0.5"

    assert_nil @client.get("https://mixed.example/")
    assert_not_requested :get, /mixed/
  end

  test "prefers IPv4 and takes public IPv6" do
    resolve "both.example", "2606:2800:220:1::1", PUBLIC_IP
    resolve "six.example", "2606:2800:220:1::1"
    stub_request(:get, /example/).to_return(body: "hello")
    addresses = sequence("addresses")
    Net::HTTP.any_instance.expects(:ipaddr=).with(PUBLIC_IP).in_sequence(addresses)
    Net::HTTP.any_instance.expects(:ipaddr=).with("2606:2800:220:1::1").in_sequence(addresses)

    assert_equal "hello", @client.get("https://both.example/")
    assert_equal "hello", @client.get("https://six.example/")
  end

  test "resolves literal addresses in every notation before it connects" do
    Addrinfo.unstub(:getaddrinfo)
    [ "http://127.0.0.1/", "http://2130706433/", "http://0x7f.1/", "http://[::1]/", "http://[::ffff:7f00:1]/" ].each do |url|
      assert_nil @client.get(url), url
    end
    assert_not_requested :get, /.*/
  end

  test "refuses other schemes, ports and credentials" do
    [ "file:///etc/passwd", "ftp://shop.example/", "gopher://shop.example/", "https://shop.example:8443/",
      "http://shop.example:6379/", "https://user:secret@shop.example/", "https:///", "not a url", "data:image/png;base64,AA" ].each do |url|
      assert_nil @client.get(url), url
    end
    assert_not_requested :get, /.*/
  end

  test "follows a redirect to another public host and names where it ended" do
    resolve "www.shop.example", PUBLIC_IP
    stub_request(:get, "https://shop.example/").to_return(status: 301, headers: { "Location" => "https://www.shop.example/en" })
    stub_request(:get, "https://www.shop.example/en").to_return(status: 302, headers: { "Location" => "/home" })
    stub_request(:get, "https://www.shop.example/home").to_return(body: "hello")

    page = @client.page("https://shop.example/")

    assert_equal [ "https://www.shop.example/home", "hello" ], [ page.url, page.body ]
  end

  test "checks the target of every redirect" do
    resolve "inside.example", "192.168.1.1"
    resolve "169.254.169.254", "169.254.169.254"
    resolve "localhost", "127.0.0.1"
    resolve "::1", "::1"
    [ "http://inside.example/", "http://169.254.169.254/latest/meta-data/", "http://localhost/", "http://[::1]/",
      "file:///etc/passwd", "https://shop.example:8080/", "http://" ].each do |target|
      stub_request(:get, "https://shop.example/").to_return(status: 302, headers: { "Location" => target })

      assert_nil @client.get("https://shop.example/"), target
    end
    assert_requested :get, /.*/, times: 7
  end

  test "a name that turns private for the redirect is refused" do
    Addrinfo.stubs(:getaddrinfo).with { |host, *| host == "rebind.example" }
      .returns([ Addrinfo.tcp(PUBLIC_IP, 0) ]).then.returns([ Addrinfo.tcp("127.0.0.1", 0) ])
    stub_request(:get, "https://rebind.example/").to_return(status: 302, headers: { "Location" => "/again" })

    assert_nil @client.get("https://rebind.example/")
    assert_not_requested :get, "https://rebind.example/again"
  end

  test "gives up on endless redirects" do
    stub_request(:get, "https://shop.example/").to_return(status: 302, headers: { "Location" => "/" })

    assert_nil @client.get("https://shop.example/")
    assert_requested :get, "https://shop.example/", times: 4
  end

  test "drops an answer over the limit" do
    stub_request(:get, "https://shop.example/").to_return(body: "x" * 11)

    assert_nil @client.get("https://shop.example/", max_bytes: 10)
    assert_equal "x" * 11, @client.get("https://shop.example/", max_bytes: 11)
  end

  test "treats failures as nothing found" do
    [ Errno::ECONNREFUSED, Net::ReadTimeout, OpenSSL::SSL::SSLError, EOFError, SocketError ].each do |error|
      stub_request(:get, "https://shop.example/").to_raise(error)
      assert_nil @client.get("https://shop.example/"), error.name
    end

    stub_request(:get, "https://shop.example/").to_return(status: 403, body: "blocked")
    assert_nil @client.get("https://shop.example/")

    Addrinfo.stubs(:getaddrinfo).raises(Socket::ResolutionError)
    assert_nil @client.get("https://shop.example/")
  end

  test "plain http goes past a proxy, which would resolve the name itself" do
    stub_request(:get, /shop/).to_return(body: "hello")
    ClimateControl.modify(http_proxy: "http://proxy.example:3128", https_proxy: "http://proxy.example:3128") do
      http = @client.send(:connection_to, URI("http://shop.example/"), PUBLIC_IP)
      https = @client.send(:connection_to, URI("https://shop.example/"), PUBLIC_IP)

      assert_not http.proxy?
      assert https.proxy?
      assert_equal PUBLIC_IP, https.ipaddr
    end
  end

  private
    def resolve(host, *addresses)
      Addrinfo.stubs(:getaddrinfo).with { |name, *| name == host }.returns(addresses.map { |address| Addrinfo.tcp(address, 0) })
    end
end
