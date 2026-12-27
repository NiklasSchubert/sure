# frozen_string_literal: true

# The logo of an account: the image itself, the icons found for its domain, and
# choosing or uploading one.
class Api::V1::AccountLogosController < Api::V1::BaseController
  include Api::V1::AccountLookup

  before_action :ensure_read_scope, only: %i[show candidates]
  before_action :ensure_write_scope, only: %i[create destroy]
  before_action :set_account
  before_action :ensure_account_write_permission, except: :show
  before_action :reject_property, except: :show

  # GET /api/v1/accounts/:account_id/logo
  def show
    logo = @account.logo
    is_servable = logo.attached? && Account::LOGO_CONTENT_TYPES.include?(logo.blob.content_type)
    return head :not_found unless is_servable

    # Served from here, as storage redirects require browser auth.
    expires_in 1.minute, public: false
    response.headers["Vary"] = "Authorization, X-Api-Key"
    response.headers["X-Content-Type-Options"] = "nosniff"
    send_data logo.download, type: logo.blob.content_type, disposition: "inline", filename: "account-logo"
  end

  # GET /api/v1/accounts/:account_id/logo/candidates
  def candidates
    options = helpers.account_logo_options(@account, Account::LogoFetcher.new(@account).candidates)
    render_json({
      candidates: options.reject { |option| option.source == "stored" }.map do |option|
        { choice: option.source, label: option.label, image: option.src, current: option.current }
      end
    })
  end

  # POST /api/v1/accounts/:account_id/logo
  #
  # Takes an uploaded `file` or the `choice` of a candidate.
  def create
    return upload if params[:file].is_a?(ActionDispatch::Http::UploadedFile)
    return render_validation_error(I18n.t("api.accounts.logo_missing")) unless params[:choice].is_a?(String) && params[:choice].present?

    choose(params[:choice])
  end

  # DELETE /api/v1/accounts/:account_id/logo
  def destroy
    choose("remove")
  end

  private

    # The web's property form has no logo.
    def reject_property
      render_validation_error(I18n.t("api.accounts.no_logo")) if @account.property?
    end

    def upload
      form = Account::Form.new(@account)
      return render_validation_error(form.error) unless form.update({ logo: params[:file] }.with_indifferent_access)

      render_details
    end

    def choose(choice)
      form = Account::Form.new(@account, logo_choice: choice)
      return render_validation_error(form.error) unless form.update({}.with_indifferent_access)
      return render_validation_error(I18n.t("accounts.update.logo_not_applied")) unless form.logo_applied?

      render_details
    end

    def render_details
      @account.reload
      render "api/v1/account_details/show"
    end
end
