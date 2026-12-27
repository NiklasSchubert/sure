# frozen_string_literal: true

# Adds the default categories, or deletes all categories, as the web's
# category page does.
class Api::V1::CategorySetsController < Api::V1::BaseController
  include Api::V1::CountedDeletion

  before_action -> { authorize_scope!(:write) }
  before_action :reject_guest_writes!

  # POST /api/v1/categories/defaults
  #
  # Adds those the family lacks, named in the user's language as on the web.
  def create
    if family.categories_locked?
      return render_json({ error: "categories_locked", message: t("categories.index.locked_message") }, status: :unprocessable_entity)
    end

    # The request got its locale before the user was known
    switch_locale { family.categories.bootstrap! }
    head :no_content
  end

  # DELETE /api/v1/categories/all
  def destroy
    destroy_all_counted(family.categories, family: family)
  end

  private

    def family
      current_resource_owner.family
    end
end
