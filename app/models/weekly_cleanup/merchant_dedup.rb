# Deterministic merchant de-duplication: name normalization + character-trigram
# (Jaccard) similarity, clustered with union-find. No LLM, no DB extensions —
# pure Ruby so it behaves identically on every install.
#
# Result carries the total merchant count plus the duplicate clusters so the
# report can present "351 merchants, 12 duplicate clusters (3.4% clustered)"
# style coverage.
class WeeklyCleanup::MerchantDedup
  SIMILARITY_THRESHOLD = 0.6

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
    normalized = @merchants.map { |m| [ m, self.class.normalize(m.name) ] }
    # Skip merchants whose name normalizes to nothing (e.g. "###").
    normalized = normalized.reject { |_, n| n.blank? }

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

    # Only names that share a word, or are the same but for spaces, get compared.
    trigrams_of = Hash.new { |hash, name| hash[name] = trigrams(name) }
    buckets = Hash.new { |hash, part| hash[part] = [] }
    normalized.each do |merchant, name|
      [ *name.split, name.delete(" ") ].uniq.each { |part| buckets[part] << [ merchant, name ] }
    end
    buckets.each_value do |bucket|
      bucket.combination(2) do |(ma, na), (mb, nb)|
        next if find.(ma.object_id) == find.(mb.object_id)

        is_same = na.delete(" ") == nb.delete(" ")
        union.(ma.object_id, mb.object_id) if is_same || jaccard(trigrams_of[na], trigrams_of[nb]) >= SIMILARITY_THRESHOLD
      end
    end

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

  def self.normalize(name)
    Merchant::NameKey.words(name)
  end

  private
    def trigrams(str)
      padded = "  #{str} "
      padded.chars.each_cons(3).map(&:join).to_set
    end

    def jaccard(a, b)
      return 1.0 if a == b
      return 0.0 if a.empty? || b.empty?

      (a & b).size.to_f / (a | b).size
    end
end
