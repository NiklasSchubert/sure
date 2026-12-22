# frozen_string_literal: true

# Changes, deletes and merges categories by the web's rules. The category lock
# only stops new categories, so it does not apply here.
class Api::V1::CategoryChangesController < Api::V1::BaseController
  SOURCES_NOT_FOUND = "Some of the categories to merge were not found"
  private_constant :SOURCES_NOT_FOUND

  before_action :ensure_write_scope
  before_action :reject_guest_writes!
  before_action :set_category, only: %i[update destroy]

  # PATCH /api/v1/categories/:id
  def update
    attributes = category_params
    parent_error = parent_error_for(attributes[:parent_id])
    return render_unprocessable(parent_error) if parent_error

    if @category.update(attributes)
      render_category(@category)
    else
      render_unprocessable(*@category.errors.full_messages)
    end
  rescue ActiveRecord::RecordNotUnique
    render_unprocessable("Name has already been taken")
  end

  # DELETE /api/v1/categories/:id
  def destroy
    replacement_id = params[:replacement_category_id].presence
    replacement = find_category(replacement_id)
    return render_unprocessable("Replacement category not found") if replacement_id && replacement.nil?
    return render_unprocessable("A category cannot replace itself") if replacement == @category

    @category.replace_and_destroy!(replacement)
    head :no_content
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed => e
    render_record_error(e)
  end

  # POST /api/v1/categories/merge
  def merge
    target = find_category(params[:target_id])
    return render_unprocessable("Target category not found") unless target

    source_ids = Array.wrap(params[:source_ids]).uniq
    return render_unprocessable("Select at least one category to merge") if source_ids.empty?

    sources = source_ids.filter_map { |id| find_category(id) }
    return render_unprocessable(SOURCES_NOT_FOUND) if sources.size < source_ids.size
    return render_unprocessable("The target cannot also be merged") if sources.include?(target)

    Category::Merger.new(family: family, target_category: target, source_categories: sources.uniq).merge!
    render_category(target.reload)
  rescue Category::Merger::UnauthorizedCategoryError => e
    render_unprocessable(e.message)
  rescue ActiveRecord::RecordNotFound
    # Another request deleted one of them meanwhile
    render_unprocessable(SOURCES_NOT_FOUND)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed => e
    render_record_error(e)
  end

  private

    def family
      current_resource_owner.family
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_category
      @category = find_category(params[:id])
      return if @category

      render_json({ error: "not_found", message: "Category not found" }, status: :not_found)
    end

    def find_category(id)
      family.categories.find_by(id: id) if valid_uuid?(id)
    end

    # The parameters of POST /api/v1/categories
    def category_params
      permitted = params.require(:category).permit(:name, :color, :icon, :parent_id)
      icon = permitted.delete(:icon)
      permitted[:lucide_icon] = icon if icon.present?
      permitted
    end

    # The model accepts a category as its own parent, which would drop it from
    # every list that starts at the top level.
    def parent_error_for(parent_id)
      return if parent_id.blank?

      parent = find_category(parent_id)
      return "Parent must be a category in your family" unless parent

      "A category cannot be its own parent" if parent == @category
    end

    def render_category(category)
      render partial: "api/v1/categories/category", locals: { category: category }, formats: :json
    end

    def render_record_error(error)
      render_unprocessable(*(error.record&.errors&.full_messages.presence || [ error.message ]))
    end

    def render_unprocessable(*messages)
      render_json({
        error: "unprocessable_entity",
        message: messages.join(", "),
        errors: messages
      }, status: :unprocessable_entity)
    end
end
