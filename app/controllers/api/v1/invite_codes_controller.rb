# frozen_string_literal: true

# Codes that let someone sign up on a self-hosted server.
class Api::V1::InviteCodesController < Api::V1::BaseController
  include Api::V1::Administration

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, except: :index
  before_action :ensure_mobile_app
  before_action :ensure_self_hosted
  before_action :ensure_super_admin

  # GET /api/v1/invite_codes
  def index
    render_json({ invite_codes: InviteCode.order(:created_at, :id).map { |code| code_json(code) } })
  end

  # POST /api/v1/invite_codes
  def create
    render_json(code_json(InviteCode.create!), status: :created)
  end

  # DELETE /api/v1/invite_codes/:id
  def destroy
    raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

    InviteCode.find(params[:id]).destroy!
    head :no_content
  end

  private

    def code_json(code)
      { id: code.id, token: code.token, created_at: code.created_at }
    end
end
