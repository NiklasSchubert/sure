require "test_helper"
require "support/logo_test_helper"

class WebsiteLogo::FetcherTest < ActiveSupport::TestCase
  include LogoTestHelper

  DUCKDUCKGO_URL = "https://icons.duckduckgo.com/ip3/shop.example.ico"
  GOOGLE_URL = "https://www.google.com/s2/favicons?domain=shop.example&sz=256"

  setup do
    Addrinfo.stubs(:getaddrinfo).returns([ Addrinfo.tcp("93.184.216.34", 0) ])
    stub_request(:get, /example/).to_return(status: 404)
    stub_request(:get, DUCKDUCKGO_URL).to_return(status: 404)
    stub_request(:get, GOOGLE_URL).to_return(status: 404)
    stub_request(:get, /itunes\.apple\.com/).to_return(body: { results: [] }.to_json)
    stub_request(:get, /play\.google\.com/).to_return(status: 404)
  end

  test "takes the site's own touch icon, drawn anew as a small WebP, and asks nobody else" do
    site '<link rel="icon" href="/small.png" sizes="32x32"><link rel="Apple-Touch-Icon" href="img/touch.png">'
    stub_request(:get, "https://shop.example/img/touch.png").to_return(body: png(180))

    picture = Vips::Image.new_from_buffer(fetch, "")

    assert_equal [ 128, 128, "webpload_buffer" ], [ picture.width, picture.height, picture.get("vips-loader") ]
    assert_not_requested :get, /small\.png|duckduckgo|google|apple\.com/
  end

  test "asks the largest declared icon first and skips SVG" do
    site <<~HTML
      <link rel="icon" href="/a.svg" sizes="any"><link rel="icon" type="image/svg+xml" href="/b" sizes="512x512">
      <link rel="shortcut icon" href="/c.png" sizes="96x96"><link rel="icon" href="//cdn.shop.example/d.png" sizes="256x256">
      <link rel="stylesheet" href="/e.png">
    HTML
    stub_request(:get, "https://cdn.shop.example/d.png").to_return(body: png(256))

    assert fetch
    assert_not_requested :get, %r{/(a\.svg|b|c\.png|e\.png)\z}
  end

  test "tries the usual addresses when the page names no icon, and www when the bare domain is silent" do
    stub_request(:get, "https://www.shop.example/").to_return(body: "<html></html>")
    stub_request(:get, "https://www.shop.example/apple-touch-icon.png").to_return(body: png(120))

    assert fetch
  end

  test "the page and its icons share the time a site gets" do
    client = WebsiteLogo::PublicClient.new(time_limit: 1)
    site '<link rel="icon" href="/a.png" sizes="96x96"><link rel="icon" href="/b.png" sizes="64x64">'
    stub_request(:get, "https://shop.example/a.png").to_return { sleep(1.1) && { status: 404 } }

    assert_empty WebsiteLogo::SiteIcons.new("shop.example", client:).to_a
    assert_requested :get, "https://shop.example/a.png"
    assert_not_requested :get, "https://shop.example/b.png"
  end

  test "goes on to DuckDuckGo, then Google" do
    stub_request(:get, DUCKDUCKGO_URL).to_return(body: png(64, color: [ 0, 200, 0 ]))
    stub_request(:get, GOOGLE_URL).to_return(body: png(256))
    assert_greenish fetch
    assert_not_requested :get, GOOGLE_URL

    stub_request(:get, DUCKDUCKGO_URL).to_return(status: 404)
    assert fetch
  end

  test "asks the app stores last, for apps of the site itself only" do
    icon = ->(auto) do
      Account::LogoFetcher::Icon.new(key: "x", source: "appstore", name: "Shop", body: png(512), size: 512,
                                     content_type: "image/png", extension: "png", auto:)
    end
    Account::LogoFetcher::AppStore.any_instance.stubs(:icons).returns([ icon.(false) ])
    assert_nil fetch

    Account::LogoFetcher::AppStore.any_instance.stubs(:icons).returns([ icon.(false), icon.(true) ])
    assert fetch
  end

  test "never asks Yandex or RuStore" do
    assert_nil fetch
    assert_not_requested :get, /yandex|rustore/
  end

  test "a blurred icon only counts when no source has a better one" do
    stub_request(:get, DUCKDUCKGO_URL).to_return(body: png(32, color: [ 0, 200, 0 ]))
    assert_greenish fetch

    stub_request(:get, GOOGLE_URL).to_return(body: png(48, color: [ 200, 0, 0 ]))
    assert_not_greenish fetch
  end

  test "takes the PNG out of an ICO and skips one with bitmaps only" do
    stub_request(:get, DUCKDUCKGO_URL).to_return(body: ico(png(64)))
    assert fetch

    stub_request(:get, DUCKDUCKGO_URL).to_return(body: ico("BM".b + "\x00" * 100))
    assert_nil fetch
  end

  test "takes the widest picture of an ICO, however many entries claim the whole file" do
    small = png(48)
    large = png(96, color: [ 0, 200, 0 ])
    directory = 6 + 16 * 2
    stub_request(:get, DUCKDUCKGO_URL).to_return(
      body: ico_header(2) + ico_entry(small.bytesize, directory) + ico_entry(large.bytesize, directory + small.bytesize) + small + large
    )
    assert_greenish fetch

    count = 5_000
    start = 6 + 16 * count
    padded = png(64) + "\x00" * 500.kilobytes
    stub_request(:get, DUCKDUCKGO_URL).to_return(body: ico_header(count) + ico_entry(padded.bytesize, start) * count + padded)
    assert fetch
  end

  test "skips what only claims to be a picture" do
    broken = "\x89PNG\r\n\x1a\n".b + [ 13 ].pack("N") + "IHDR" + [ 64, 64 ].pack("NN") + "junk" + "IEND\xAEB`\x82".b
    [ "<svg xmlns='http://www.w3.org/2000/svg'><script/></svg>", "<html></html>", broken, png(4200) ].each do |body|
      stub_request(:get, DUCKDUCKGO_URL).to_return(body:, headers: { "Content-Type" => "image/png" })
      assert_nil fetch
    end
  end

  private
    def fetch = WebsiteLogo::Fetcher.new("shop.example").webp

    def site(head)
      stub_request(:get, "https://shop.example/").to_return(body: "<html><head>#{head}</head></html>")
    end

    def ico(picture) = ico_header(1) + ico_entry(picture.bytesize, 22) + picture

    def ico_header(count) = "\x00\x00\x01\x00".b + [ count ].pack("v")

    def ico_entry(size, offset) = [ 64, 64, 0, 0 ].pack("C4") + [ 1, 32, size, offset ].pack("vvVV")

    def greenish?(webp)
      red, green = Vips::Image.new_from_buffer(webp, "").getpoint(5, 5)
      green > red
    end

    def assert_greenish(webp) = assert(greenish?(webp))
    def assert_not_greenish(webp) = assert_not(greenish?(webp))
end
