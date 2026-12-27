# The brand names that ship with Sure, by which spellings of a well-known merchant
# are recognized without any request. script/merchant_brands/build.rb writes them.
class Merchant::BrandCatalogue
  PATH = Rails.root.join("config/merchant_brands.json")
  # Shorter names stand for too many things to be sure
  MIN_CERTAIN_LENGTH = 4
  MIN_CERTAIN_JAPANESE_LENGTH = 3
  MIN_PREFIX_LENGTH = 3
  JAPANESE = /[\p{Han}\p{Hiragana}\p{Katakana}]/

  # umbrella is the name several brands share, such as "Aldi" for "Aldi Nord".
  Brand = Data.define(:name, :website, :umbrella) do
    def related_to?(other)
      self == other || umbrella == other.name || other.umbrella == name
    end
  end

  # What a name stands for. Complete when the whole name is a known spelling, and
  # not only its beginning. Certain when it also is one brand's alone, neither short
  # nor an everyday word, somebody's name or another business.
  Identity = Data.define(:brands, :complete, :certain) do
    alias_method :complete?, :complete
    alias_method :certain?, :certain

    def brand
      brands.first
    end
  end

  class << self
    delegate :identify, to: :instance

    private
      def instance
        @instance ||= new(JSON.parse(PATH.read))
      end
  end

  def initialize(catalogue)
    @brands = catalogue.fetch("brands").map { |brand| Brand.new(name: brand["name"], website: brand["website"], umbrella: brand["umbrella"]) }
    @brand_numbers = catalogue.fetch("spellings")
    @generic = catalogue.fetch("generic").to_set
    @uncertain = catalogue.fetch("uncertain").to_set
  end

  # @return [Identity, nil]
  def identify(name)
    words = Merchant::NameKey.words(name)
    key = words.delete(" ")
    brands = brands_for(key)
    return Identity.new(brands: brands, complete: true, certain: brands.one? && distinctive?(key)) if brands.any?

    beginning = beginnings(words, key).find { |start| brands_for(start).any? && !@generic.include?(start) }
    Identity.new(brands: brands_for(beginning), complete: false, certain: false) if beginning
  end

  private
    def brands_for(key)
      Array(@brand_numbers[key]).map { |number| @brands[number] }
    end

    def distinctive?(key)
      min_length = key.match?(JAPANESE) ? MIN_CERTAIN_JAPANESE_LENGTH : MIN_CERTAIN_LENGTH
      key.length >= min_length && !@generic.include?(key) && !@uncertain.include?(key)
    end

    # From the longest to the shortest. Japanese is written without spaces.
    def beginnings(words, key)
      lengths = key.match?(JAPANESE) ? (1...key.length) : words.split.map(&:length).inject([]) { |sums, length| sums << (sums.last.to_i + length) }
      lengths.to_a.reverse.select { |length| length >= MIN_PREFIX_LENGTH && length < key.length }.map { |length| key.first(length) }
    end
end
