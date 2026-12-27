# Deterministic merchant de-duplication: name normalization + character-trigram
# (Jaccard) similarity, clustered with union-find. No LLM, no DB extensions —
# pure Ruby so it behaves identically on every install.
#
# Result carries the total merchant count plus the duplicate clusters so the
# report can present "351 merchants, 12 duplicate clusters (3.4% clustered)"
# style coverage.
class WeeklyCleanup::MerchantDedup
  SIMILARITY_THRESHOLD = 0.6
  # A word that more merchants have says little, and comparing all of them takes long
  MAX_SHARING_WORD = 100

  Result = Data.define(:total, :clustered, :clusters) do
    def coverage_pct
      return 0 if total.zero?

      (clustered.to_f / total * 100).round(1)
    end
  end

  Cluster = Data.define(:members, :normalized_name)

  def self.call(merchants)
    new(merchants).call
  end

  def initialize(merchants)
    @merchants = merchants.to_a
  end

  def call
    parent = {}
    find = ->(x) {
      root = x
      root = parent[root] while parent[root] && parent[root] != root
      # path compression
      while parent[x] && parent[x] != x
        parent[x], x = root, parent[x]
      end
      root
    }
    union = ->(a, b) { parent[find.(a)] = find.(b) }

    similar_pairs.each { |a, b| union.(a.object_id, b.object_id) unless find.(a.object_id) == find.(b.object_id) }

    groups = normalized.group_by { |m, _| find.(m.object_id) }.values
    clusters = groups.select { |g| g.size > 1 }.map do |group|
      members = group.map(&:first).sort_by(&:name)
      Cluster.new(members: members, normalized_name: self.class.normalize(members.first.name))
    end.sort_by { |c| -c.members.size }

    Result.new(
      total: @merchants.size,
      clustered: clusters.sum { |c| c.members.size },
      clusters: clusters
    )
  end

  # Only names that share a rare word, or are the same but for spaces, get compared.
  def similar_pairs
    buckets = Hash.new { |hash, part| hash[part] = [] }
    normalized.each do |merchant, name|
      [ *name.split, name.delete(" ") ].uniq.each { |part| buckets[part] << [ merchant, name ] }
    end
    pairs = buckets.each_value.reject { |bucket| bucket.size > MAX_SHARING_WORD }
      .flat_map { |bucket| bucket.combination(2).select { |(_, name), (_, other_name)| similar?(name, other_name) } }
    pairs.map { |pair| pair.map(&:first) }.uniq { |pair| pair.map(&:object_id) }
  end

  # Compares one merchant with all others that share a word.
  def similar_to(merchant)
    _, name = normalized.find { |candidate, _| candidate == merchant }
    return [] if name.nil?

    words = name.split
    normalized.select do |other, other_name|
      other != merchant && (words.intersect?(other_name.split) || name.delete(" ") == other_name.delete(" ")) && similar?(name, other_name)
    end.map(&:first)
  end

  def self.normalize(name)
    Merchant::NameKey.words(name)
  end

  private
    # Without merchants whose name normalizes to nothing (e.g. "###").
    def normalized
      @normalized ||= @merchants.map { |merchant| [ merchant, self.class.normalize(merchant.name) ] }.reject { |_, name| name.blank? }
    end

    def similar?(name, other_name)
      name.delete(" ") == other_name.delete(" ") || jaccard(trigrams(name), trigrams(other_name)) >= SIMILARITY_THRESHOLD
    end

    def trigrams(str)
      @trigrams ||= {}
      @trigrams[str] ||= "  #{str} ".chars.each_cons(3).map(&:join).to_set
    end

    def jaccard(a, b)
      return 1.0 if a == b
      smaller, larger = [ a.size, b.size ].minmax
      return 0.0 if smaller < larger * SIMILARITY_THRESHOLD

      (a & b).size.to_f / (a | b).size
    end
end
