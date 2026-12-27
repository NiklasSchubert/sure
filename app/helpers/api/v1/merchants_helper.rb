# frozen_string_literal: true

module Api::V1::MerchantsHelper
  # Logos from this server require the same API credentials as their merchant.
  # Those that ship with Sure are left out: the app has them too.
  def api_merchant_logo_url(merchant)
    # Transferred accounts can still reference merchants in their former family.
    return nil if merchant.is_a?(FamilyMerchant) && merchant.family_id != Current.family&.id

    if (blob = merchant.logo.blob)
      logo_api_v1_merchant_url(merchant, v: blob.checksum)
    elsif merchant.delivered_logo_url
      merchant.delivered_logo_url
    elsif (version = merchant.website_logo&.version)
      logo_api_v1_merchant_url(merchant, v: version)
    else
      merchant.brandfetch_url
    end
  end
end
