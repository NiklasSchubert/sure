# The bank user (PSU) being present in a client right now. Banks cap the
# fetches made without them at a few a day, and Enable Banking counts a fetch
# as made with them when it carries their IP address and user agent.
#
# Kept in the cache, shared with the workers, because it is only true for minutes.
class EnableBankingItem::PsuPresence
  TTL = 10.minutes

  class << self
    def find(family_id)
      attributes = Rails.cache.read(cache_key(family_id))
      new(**attributes) if attributes
    end

    def cache_key(family_id)
      "enable_banking_psu_presence/#{family_id}"
    end
  end

  attr_reader :ip, :user_agent

  def initialize(ip:, user_agent:)
    @ip = ip
    @user_agent = user_agent
  end

  def remember_for(family)
    Rails.cache.write(self.class.cache_key(family.id), { ip: ip, user_agent: user_agent }, expires_in: TTL)
  end

  def public_ip?
    NetworkAddress.public?(ip)
  end

  # Enable Banking rejects a request that carries only some of the headers the
  # bank requires.
  def satisfies?(enable_banking_item)
    required = Array(enable_banking_item.aspsp_required_psu_headers).map { |header| header.to_s.downcase }
    (required - headers.keys.map(&:downcase)).empty?
  end

  def headers
    { "Psu-Ip-Address" => ip.presence, "Psu-User-Agent" => user_agent.presence }.compact
  end
end
