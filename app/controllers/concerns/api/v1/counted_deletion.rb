# frozen_string_literal: true

# Deletes a whole collection only when it is as large as the user was told.
module Api::V1::CountedDeletion
  extend ActiveSupport::Concern

  private

    # The lock on the family keeps out records created meanwhile: their foreign
    # key needs a lock on the same row.
    def destroy_all_counted(records, family:)
      count = params[:count].to_s
      return render_validation_error("count must be the number of records to delete") unless count.match?(/\A\d+\z/)

      deleted = family.with_lock { records.destroy_all if records.count == count.to_i }
      return head :no_content if deleted

      render_json({ error: "count_changed", message: "The list has changed since it was counted" }, status: :conflict)
    end
end
