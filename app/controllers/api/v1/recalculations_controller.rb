# frozen_string_literal: true

# The background job that brings an account's balances and holdings up to date
# after one of its entries changed.
class Api::V1::RecalculationsController < Api::V1::BaseController
  include Api::V1::AccountLookup

  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, only: :create
  before_action :set_account
  before_action :ensure_account_write_permission, only: :create

  # GET /api/v1/accounts/:account_id/recalculation
  def show
    render_recalculation(@account.syncs.ordered.first)
  end

  # POST /api/v1/accounts/:account_id/recalculation
  #
  # Answers with the one already waiting or running, if there is one. Fetches
  # nothing from a bank.
  def create
    render_recalculation(@account.sync_later, status: :accepted)
  end

  private

    def render_recalculation(sync, status: :ok)
      render_json({ id: sync&.id, status: sync&.status, in_progress: sync&.in_progress? || false }, status: status)
    end
end
