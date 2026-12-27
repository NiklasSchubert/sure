# frozen_string_literal: true

# Whether spellings of well-known brands get the same merchant without asking.
class Api::V1::MerchantMatchingsController < Api::V1::BaseController
  wrap_parameters false

  before_action -> { authorize_scope!(:write) }
  before_action :reject_guest_writes!

  # PATCH /api/v1/merchant_matching
  def update
    auto_merge = params[:auto_merge]
    unless auto_merge.in?([ true, false ])
      message = "auto_merge must be true or false"
      return render_json({ error: "unprocessable_entity", message: message, errors: [ message ] }, status: :unprocessable_entity)
    end

    current_resource_owner.family.switch_auto_merge_merchants!(auto_merge)
    render_json({ auto_merge: auto_merge })
  end
end
