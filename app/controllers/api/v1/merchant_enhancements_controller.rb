# frozen_string_literal: true

# Lets AI look up the websites of merchants that came from a bank, as the
# web's merchant page does.
class Api::V1::MerchantEnhancementsController < Api::V1::BaseController
  include AiFeatureGuard

  before_action :ensure_read_scope, only: :show
  before_action -> { authorize_scope!(:write) }, only: :create
  before_action :reject_guest_writes!, only: :create
  requires_ai :enhance_merchants, only: :create

  # GET /api/v1/merchants/enhancement
  def show
    availability = Ai.availability(:enhance_merchants, family: family, user: current_resource_owner)

    render_json({
      available: availability.available? && !current_resource_owner.guest?,
      unavailable_reason: availability.reason,
      running: EnhanceProviderMerchantsJob.running?(family),
      enhanceable_count: enhanceable_count
    })
  end

  # POST /api/v1/merchants/enhancement
  def create
    unless EnhanceProviderMerchantsJob.start(family)
      return render_json({ error: "already_running", message: t("family_merchants.enhance.already_running") }, status: :conflict)
    end

    render_json({ message: t("family_merchants.enhance.success") }, status: :accepted)
  end

  private

    def family
      current_resource_owner.family
    end

    def enhanceable_count
      family.assigned_merchants_for(current_resource_owner)
            .where(type: "ProviderMerchant", website_url: [ nil, "" ])
            .count
    end
end
