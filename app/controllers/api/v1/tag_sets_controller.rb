# frozen_string_literal: true

# Deletes all tags, as the web's tag page does.
class Api::V1::TagSetsController < Api::V1::BaseController
  include Api::V1::CountedDeletion

  before_action -> { authorize_scope!(:write) }
  before_action :reject_guest_writes!

  # DELETE /api/v1/tags/all
  def destroy
    family = current_resource_owner.family
    destroy_all_counted(family.tags, family: family)
  end
end
