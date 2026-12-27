# frozen_string_literal: true

# An account with everything its form edits and what the user may do with it.
class Api::V1::AccountDetailsController < Api::V1::BaseController
  include Api::V1::AccountLookup

  before_action :ensure_read_scope
  before_action :set_account

  # GET /api/v1/accounts/:account_id/details
  def show
  end
end
