# Logos of well-known brands that ship with Sure, so that they show without any
# request to another server. script/brand_logos/generate.mjs writes them.
module BrandLogo
  INDEX = JSON.parse(Rails.root.join("config/brand_logos.json").read).freeze

  module_function

  def url_for(merchant)
    slug = slug_for(merchant)
    ActionController::Base.helpers.image_path("brand_logos/#{slug}.svg") if slug
  end

  # A website tells brands of the same name apart, so the name only counts
  # without one.
  def slug_for(merchant)
    domain = WebsiteLogo.domain_from(merchant.website_url)
    return INDEX["names"][normalize(merchant.name)] unless domain

    labels = domain.split(".")
    parents = labels.each_index.map { |index| labels.drop(index).join(".") }
    parents.filter_map { |parent| INDEX["domains"][parent] }.first
  end

  # The generator and the app normalize the same way.
  def normalize(name)
    name.to_s.unicode_normalize(:nfkc).downcase.gsub(/[^\p{L}\p{N}&+]/, "")
  end
end
