# frozen_string_literal: true

# What the account forms offer to choose from.
class Api::V1::AccountFormsController < Api::V1::BaseController
  before_action :ensure_read_scope

  # GET /api/v1/account_form
  def show
    @family = current_resource_owner.family
  end
end
