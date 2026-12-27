class WebsiteLogosController < ApplicationController
  def show
    website_logo = WebsiteLogo.where.not(version: nil).find(params[:id])

    # The address changes with the picture.
    expires_in 1.year, public: false, immutable: true
    send_data website_logo.data, type: WebsiteLogo::CONTENT_TYPE, disposition: "inline"
  end
end
