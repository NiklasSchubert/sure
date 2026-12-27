# Fetches of the including job take turns. It defines PACE_KEY, the name of its
# queue, and SPACING, the time between two fetches.
module PacedLogoFetch
  extend ActiveSupport::Concern

  MAX_SLOT_PROBES = 50

  class_methods do
    # Each fetch claims the next free time slot in the shared cache (Redis in
    # production), so imports, the nightly backfill and single domain changes
    # share one queue. A claim lasts until its slot has passed; a lone domain
    # change usually fetches at once.
    def perform_paced(*arguments)
      spacing = self::SPACING.to_i
      now = Time.current.to_i
      # The next slot others claimed is only a hint where to start probing.
      first = [ now / spacing, Rails.cache.read(self::PACE_KEY).to_i ].max
      slot = (first...first + MAX_SLOT_PROBES).find do |candidate|
        Rails.cache.write("#{self::PACE_KEY}:#{candidate}", true, unless_exist: true, expires_in: (candidate * spacing - now + 60).seconds)
      end
      # A cache that refuses every claim (Redis down) must not hold up the
      # caller, so the fetch goes unpaced.
      return perform_later(*arguments) unless slot

      Rails.cache.write(self::PACE_KEY, slot + 1, expires_in: 1.day)

      set(wait: [ slot * spacing - now, 0 ].max.seconds).perform_later(*arguments)
    end
  end
end
