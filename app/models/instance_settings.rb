# The self-hosting settings.
class InstanceSettings
  # A cache clear can only reload rates and prices when a provider is configured
  def self.market_data_provider_configured?
    ExchangeRate.configured_provider.present? || Security.provider.present?
  end
end
