module LogoTestHelper
  private
    # A real picture, which the header-only fakes of the account logo tests are not
    def png(size, color: [ 200, 30, 30 ])
      Vips::Image.black(size, size, bands: 3).linear([ 1, 1, 1 ], color).cast(:uchar).copy(interpretation: :srgb).write_to_buffer(".png")
    end

    def create_website_logo(domain, version: "v1", body: "webp")
      WebsiteLogo.create!(domain:, version:, checked_at: Time.current).tap do |logo|
        logo.image.attach(io: StringIO.new(body), filename: "logo.webp", content_type: "image/webp")
      end
    end
end
