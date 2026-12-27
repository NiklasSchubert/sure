# frozen_string_literal: true

class Api::V1::UserPicturesController < Api::V1::BaseController
  include Api::V1::SettingChanges

  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, except: :show
  before_action :set_user

  # GET /api/v1/users/me/picture
  def show
    raise ActiveRecord::RecordNotFound unless @user.profile_image.attached?

    # Storage redirects require browser auth
    picture = @user.profile_image.variant(:thumbnail).processed.download
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"
    send_data picture, type: "image/webp", disposition: "inline", filename: "picture.webp"
  rescue ActiveStorage::FileNotFoundError, Vips::Error
    raise ActiveRecord::RecordNotFound
  end

  # POST /api/v1/users/me/picture
  def create
    file = params[:file]
    return render_validation_error("Pass the picture as file") unless file.is_a?(ActionDispatch::Http::UploadedFile)

    @user.update!(profile_image: file)
    render "api/v1/current_users/show"
  end

  # DELETE /api/v1/users/me/picture
  def destroy
    @user.profile_image.purge
    render "api/v1/current_users/show"
  end
end
