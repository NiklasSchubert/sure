# frozen_string_literal: true

# Uploads and removes the logo of a family's own merchant, as its web form does.
class Api::V1::MerchantLogosController < Api::V1::MerchantChangesController
  before_action :set_merchant
  before_action :ensure_own_merchant

  # POST /api/v1/merchants/:id/logo
  def create
    file = params[:file]
    return render_unprocessable("Choose an image to upload", code: "missing_file") unless file.is_a?(ActionDispatch::Http::UploadedFile)

    save_logo(logo: file)
  end

  # DELETE /api/v1/merchants/:id/logo
  def destroy
    save_logo(remove_logo: true)
  end

  private
    def ensure_own_merchant
      return if @merchant.is_a?(FamilyMerchant)

      render_unprocessable("Only your own merchants can have an uploaded logo", code: "not_own_merchant")
    end

    def save_logo(attributes)
      @merchant.update!(attributes)
      render_json(merchant_json(@merchant))
    rescue ActiveRecord::RecordInvalid => e
      render_record_error(e)
    end
end
