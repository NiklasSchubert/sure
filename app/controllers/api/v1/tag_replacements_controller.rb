# frozen_string_literal: true

# Deletes a tag and gives everything that carries it another one, by the web's
# rules. DELETE /api/v1/tags/:id deletes without a replacement.
class Api::V1::TagReplacementsController < Api::V1::BaseController
  before_action -> { authorize_scope!(:write) }
  before_action :reject_guest_writes!
  before_action :set_tag

  # POST /api/v1/tags/:tag_id/replacement
  def create
    replacement_id = params[:replacement_tag_id]
    return render_unprocessable("Replacement tag is required") if replacement_id.blank?

    replacement = find_tag(replacement_id)
    return render_unprocessable("Replacement tag not found") unless replacement
    return render_unprocessable("A tag cannot replace itself") if replacement == @tag

    @tag.replace_and_destroy!(replacement)
    head :no_content
  rescue ActiveRecord::RecordNotDestroyed => e
    render_unprocessable(e.message)
  rescue ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotUnique, ActiveRecord::Deadlocked
    # Another request deleted the replacement or tagged something meanwhile
    render_unprocessable("Nothing was changed because the tags are being changed elsewhere, try again")
  end

  private

    def set_tag
      @tag = find_tag(params[:tag_id])
      return if @tag

      render_json({ error: "not_found", message: "Tag not found" }, status: :not_found)
    end

    def find_tag(id)
      current_resource_owner.family.tags.find_by(id: id) if valid_uuid?(id)
    end

    def render_unprocessable(message)
      render_json({
        error: "unprocessable_entity",
        message: message,
        errors: [ message ]
      }, status: :unprocessable_entity)
    end
end
