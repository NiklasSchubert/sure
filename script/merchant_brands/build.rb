# Builds config/merchant_brands.json from OpenStreetMap's name-suggestion-index,
# with the websites it carries from Wikidata, and additions.json:
#   npm pack name-suggestion-index@9.0.20261121 && tar -xzf name-suggestion-index-9.0.20261121.tgz
#   bin/rails runner script/merchant_brands/build.rb package
#
# Run it again after changing Merchant::NameKey, which writes the spellings.
VERSION = "9.0.20261121"
COUNTRIES = { "au" => %w[001 009 053 au], "de" => %w[001 150 155 eu de], "jp" => %w[001 142 030 jp] }.freeze
# Nobody pays these, or not under this name
SKIPPED_TOPICS = %w[advertising man_made route barrier emergency landuse club highway].freeze
SKIPPED_KINDS = %w[
  atm vending_machine parcel_locker post_box post_depot letter_box playground recycling telephone photo_booth toilets
  bicycle_parking public_bookcase waste_basket trolley_bay food_sharing sample_collection bicycle_repair_station
  political_party government union social_facility social_centre blood_donation
].freeze
NAME_TAGS = /\A(?:name|brand|short_name|official_name)(?::(?:en|de|ja|ja-Latn|ja-Hira))?\z/
SHARED_HOSTS = /(?:\A|\.)(?:facebook|instagram|twitter|x|linkedin|youtube|archive|google|wikipedia|line)\.\w+\z/
INTERNATIONAL_DOMAINS = %w[com net org eu].freeze
SECOND_LEVEL_DOMAINS = %w[co com ne or net org gov go ac ad gr lg].freeze
MIN_WEBSITE_LENGTH = 4
# Two shops of one name are one business more likely than a shop and a bank
KINDS = {
  "bank" => /bank|bureau_de_change|money|payment/, "fuel" => /fuel/, "car wash" => /car_wash/, "charging" => /charging/,
  "food" => /cafe|fast_food|restaurant|pub|bar\z|bakery|pastry|coffee/, "travel" => /tourism|travel|rental|sharing/,
  "office" => /office|healthcare|clinic|hospital|dentist|doctors/, "leisure" => /leisure|cinema|gym/
}.freeze

package = Pathname(ARGV.fetch(0))
version = JSON.parse(package.join("package.json").read).fetch("version")
abort "Expected name-suggestion-index #{VERSION}, got #{version}" unless version == VERSION

topics = JSON.parse(package.join("dist/json/nsi.json").read).fetch("nsi")
wikidata = JSON.parse(package.join("dist/wikidata/wikidata.json").read).fetch("wikidata")
additions = JSON.parse(Rails.root.join("script/merchant_brands/additions.json").read)

# names are what the brand calls itself; other_names count only where no brand does.
# Names in uncertain also stand for something else, so they never decide.
Entry = Struct.new(:names, :other_names, :uncertain, :title, :website, :wikidata, :umbrella, keyword_init: true)

def key(name)
  Merchant::NameKey.key(name)
end

# A name that loses a number to the noise filter would stand for something shorter.
def spellings(names)
  names.compact_blank.filter_map do |name|
    spelling = key(name)
    spelling if spelling.present? && spelling.scan(/\d/).size == MerchantAlias.normalize(name).scan(/\d/).size
  end.uniq
end

def host(url)
  name = URI.parse(url.to_s.strip).host.to_s.downcase.delete_prefix("www.")
  name unless name.blank? || name.match?(SHARED_HOSTS)
rescue URI::InvalidURIError
  nil
end

# The domain without a subdomain, which leads to a shop, a branch finder or another country.
def domain(host)
  labels = host.split(".")
  is_second_level = labels.last.length == 2 && SECOND_LEVEL_DOMAINS.include?(labels[-2])
  labels.last(is_second_level ? 3 : 2).join(".")
end

# Only one that is named like the brand and belongs to a country it is sold in: the
# rest are those of owners, investors or other countries.
def website_of(hosts, names, countries)
  fitting = hosts.map { |host| domain(host) }.uniq.select do |candidate|
    label = candidate.split(".").first.delete("-")
    is_named_like_brand = names.any? { |name| name == label || (label.length >= MIN_WEBSITE_LENGTH && name.start_with?(label)) }
    is_named_like_brand && (INTERNATIONAL_DOMAINS + countries).include?(candidate.split(".").last)
  end
  own_country = countries.sole if countries.one?
  fitting.min_by { |candidate| [ candidate.end_with?(".#{own_country}") ? 0 : 1, candidate.end_with?(".com") ? 0 : 1 ] }
end

def kind(path)
  KINDS.find { |_, pattern| path.match?(pattern) }&.first || "shop"
end

def sold_in?(locations, country)
  includes, excludes = locations.values_at("include", "exclude").map { |places| Array(places).map { |place| place.to_s.downcase } }
  includes.any? { |place| COUNTRIES[country].include?(place) || place.start_with?("#{country}-") } && excludes.exclude?(country)
end

everywhere = topics.flat_map do |path, topic|
  tree, category, detail = path.split("/")
  next [] if tree != "brands" || SKIPPED_TOPICS.include?(category) || SKIPPED_KINDS.include?(detail)

  topic["items"].map do |item|
    names = item["tags"].select { |tag, _| tag.match?(NAME_TAGS) }.values.compact_blank
    countries = COUNTRIES.keys.select { |country| sold_in?(item["locationSet"], country) }
    item.merge("names" => names, "spellings" => spellings(names), "kind" => kind(path), "countries" => countries)
  end
end
items = everywhere.select { |item| item["countries"].any? }

# Those that companies of different kinds have, wherever they are
ambiguous = everywhere.flat_map { |item| item["spellings"].map { |spelling| [ spelling, item["kind"], item["tags"]["brand:wikidata"] || item["id"] ] } }
  .group_by(&:first).select { |_, claims| claims.map(&:last).uniq.many? && claims.map(&:second).uniq.many? }.keys.to_set

# One Wikidata entry can stand for all shops of a company, so items only count as
# the same brand when they also share a name.
groups = items.group_by { |item| item["tags"]["brand:wikidata"] || item["id"] }
entries = groups.flat_map do |id, same_id|
  hosts = [ wikidata.dig(id, "identities", "website"), *wikidata.dig(id, "officialWebsites") ].filter_map { |url| host(url) }
  clusters = same_id.each_with_object([]) do |item, found|
    same, rest = found.partition { |cluster| cluster.any? { |other| other["spellings"].intersect?(item["spellings"]) } }
    found.replace(rest + [ same.flatten(1) + [ item ] ])
  end
  clusters.map do |cluster|
    titles = cluster.flat_map { |item| item["tags"].values_at("brand", "name") }.compact
    title = titles.uniq.min_by { |name| [ name.match?(Merchant::BrandCatalogue::JAPANESE) ? 1 : 0, -titles.count(name), name.length, name ] }
    names = cluster.flat_map { |item| item["spellings"] }.uniq
    other_names = spellings(cluster.flat_map { |item| Array(item["matchNames"]) }) - names
    main_kinds = cluster.select { |item| key(item["tags"]["name"]) == key(title) }.map { |item| item["kind"] }.presence || KINDS.keys + [ "shop" ]
    # All but such as the restaurant of a furniture store
    names_of_main_kinds = [ key(title) ] | cluster.select { |item| main_kinds.include?(item["kind"]) }.flat_map { |item| item["spellings"] }
    Entry.new(
      names: names, other_names: other_names, uncertain: names - names_of_main_kinds + (names & ambiguous.to_a),
      title: title, website: website_of(hosts, names, cluster.flat_map { |item| item["countries"] }.uniq), wikidata: id
    )
  end
end

additions["brands"].each do |title, addition|
  names = spellings([ title, *addition["names"], *addition["domains"] ])
  same = entries.select { |entry| addition["wikidata"] ? entry.wikidata == addition["wikidata"] : entry.names.include?(key(title)) }
  if same.map(&:wikidata).uniq.many?
    warn "#{title}: replaces #{same.map { |entry| "#{entry.title} (#{entry.wikidata})" }.join(', ')}"
  end
  entries -= same
  # Added names win over those of others
  entries.each { |entry| entry.names -= names; entry.other_names -= names; entry.uncertain -= names }
  entries << Entry.new(
    names: names | same.flat_map(&:names), other_names: same.flat_map(&:other_names) - names,
    uncertain: same.flat_map(&:uncertain) - names, title: title,
    website: addition["domains"].first || same.filter_map(&:website).first
  )
end

additions["umbrellas"].each do |title, umbrella|
  covered = entries.select { |entry| umbrella["covers"].include?(entry.title) }
  abort "#{title} covers unknown brands" unless covered.size == umbrella["covers"].size

  covered.each { |entry| entry.umbrella = title }
  names = spellings([ title, *umbrella["domains"] ])
  entries.each { |entry| entry.names -= names; entry.other_names -= names }
  entries << Entry.new(names: names, other_names: [], uncertain: [], title: title, website: umbrella["domains"].first)
end

additions["websites"].each do |title, website|
  same = entries.select { |entry| entry.title == title }
  abort "No single brand is called #{title}" unless same.one?

  same.sole.website = website
end

entries = entries.select { |entry| entry.names.any? }.sort_by { |entry| [ entry.title, entry.website.to_s, entry.names ] }
own_names = Hash.new { |hash, spelling| hash[spelling] = [] }
other_names = Hash.new { |hash, spelling| hash[spelling] = [] }
entries.each_with_index do |entry, number|
  entry.names.each { |spelling| own_names[spelling] << number }
  entry.other_names.each { |spelling| other_names[spelling] << number }
end
domains = entries.each_with_index.flat_map { |entry, number| spellings([ entry.website ]).map { |spelling| [ spelling, number ] } }
unique_domains = domains.group_by(&:first).values.select(&:one?).flatten(1).to_h.transform_values { |number| [ number ] }
spelled = unique_domains.merge(other_names).merge(own_names).transform_values { |numbers| numbers.uniq.sort }
# Former names, and those of companies a brand bought
unlike_title = entries.flat_map { |entry| entry.other_names.reject { |name| name.include?(key(entry.title)) } } - own_names.keys
uncertain = spellings(additions["uncertain"]) | entries.flat_map(&:uncertain) | unlike_title
unknown = spellings(additions["uncertain"]).reject { |spelling| spelled.key?(spelling) }
abort "No brand is called #{unknown.join(', ')}" if unknown.any?

catalogue = {
  source: "name-suggestion-index #{VERSION}, see script/merchant_brands/NOTICE.md",
  generic: spellings(additions["generic"]).sort,
  uncertain: (uncertain & spelled.keys).sort,
  spellings: spelled.sort.to_h { |spelling, numbers| [ spelling, numbers.one? ? numbers.first : numbers ] },
  brands: entries.map { |entry| { name: entry.title, website: entry.website, umbrella: entry.umbrella }.compact }
}
lines = catalogue.map do |section, content|
  rows = case content
  when Hash then "{\n#{content.map { |k, v| "#{k.to_json}:#{v.to_json}" }.join(",\n")}\n}"
  when Array then "[\n#{content.map(&:to_json).join(",\n")}\n]"
  else content.to_json
  end
  "#{section.to_s.to_json}:#{rows}"
end
Rails.root.join("config/merchant_brands.json").write("{\n#{lines.join(",\n")}\n}\n")
Rails.root.join("script/merchant_brands/NOTICE.md").write(<<~NOTICE)
  # Brand names

  `config/merchant_brands.json` is built from the
  [name-suggestion-index](https://github.com/osmlab/name-suggestion-index) #{VERSION} of the OpenStreetMap community,
  from the websites it takes from [Wikidata](https://www.wikidata.org) ([CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)),
  and from `additions.json`.

  The names are trademarks of their owners. They are used only to recognize a merchant, and do not mean that its owner
  endorses this project.

  License of the name-suggestion-index:

  #{package.join("LICENSE.md").read.strip}
NOTICE
puts "#{entries.size} brands, #{spelled.size} spellings, #{spelled.values.count(&:many?)} of several brands, #{(uncertain & spelled.keys).size} uncertain"
