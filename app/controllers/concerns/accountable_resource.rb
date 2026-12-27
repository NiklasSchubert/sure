module AccountableResource
  extend ActiveSupport::Concern

  included do
    include Periodable, StreamExtensions

    before_action :set_account, only: [ :show ]
    before_action :set_manageable_account, only: [ :edit, :update ]
    before_action :set_link_options, only: :new
  end

  class_methods do
    def permitted_accountable_attributes(*attrs)
      @permitted_accountable_attributes = attrs if attrs.any?
      @permitted_accountable_attributes ||= [ :id ]
    end
  end

  def new
    @account = Current.family.accounts.build(
      currency: Current.family.currency,
      accountable: accountable_type.new
    )
  end

  def show
    @chart_view = params[:chart_view] || "balance"
    @q = params.fetch(:q, {}).permit(:search)
    entries = @account.entries.search(@q).reverse_chronological

    @pagy, @entries = pagy(entries, limit: safe_per_page(10))
  end

  def edit
  end

  def create
    form = Account::Form.create!(
      account_params.except(:return_to),
      family: Current.family,
      owner: Current.user,
      logo_choice: logo_choice
    )
    @account = form.account
    alert_logo_not_applied unless form.logo_applied?

    # Prefer the form-carried return_to, then the session value StoreLocation
    # captured from `?return_to=` (survives multi-step flows where the param
    # isn't threaded), then the account page. The form param is sanitized here
    # (the session value is already filtered at store time); the session is
    # consumed with delete so a stale value can't leak into a later flow.
    return_path = safe_return_to(account_params[:return_to]) || session.delete(:return_to).presence || @account
    redirect_to return_path,
                notice: t("accounts.create.success", type: accountable_type.name.underscore.humanize)
  rescue ActiveRecord::RecordInvalid => e
    # `create_and_sync` saves with `save!`. A validation the user can trip from
    # the form (a half-filled loan rate change, say) must come back as the form
    # with the error and what they typed, not as the generic 422 page. The
    # transaction above has already rolled back. The record on the exception is
    # usually the unsaved account with its nested accountable still attached --
    # but the opening valuation's `entries.create!` or `lock_saved_attributes!`
    # can raise too, and then it is an Entry or the accountable, neither of
    # which the form can render. Recover the account through it, or rebuild
    # it from what was submitted so the form comes back filled in rather
    # than blank.
    @account = if e.record.is_a?(Account)
      e.record
    else
      e.record.try(:account) || rebuilt_account_from_submission
    end
    @error_message = e.record.errors.full_messages.join(", ").presence || e.message
    # The `new` template's method-selection branch reads `@provider_configs`,
    # which the `new` action's before_action sets up; this render needs it too.
    set_link_options
    render :new, status: :unprocessable_entity
  end

  def update
    form = Account::Form.new(@account, logo_choice: logo_choice)

    unless form.update(account_params.except(:return_to))
      @error_message = form.error
      render :edit, status: :unprocessable_entity
      return
    end

    alert_logo_not_applied unless form.logo_applied?
    @account_updated = true

    notice = t("accounts.update.success", type: accountable_type.name.underscore.humanize)
    respond_to do |format|
      format.html { redirect_back_or_to account_path(@account), notice: notice }
      # The form submitted through Turbo from the modal: return to the page it
      # was opened on with a "replace" visit, which Turbo turns into a
      # morphing refresh of the same page, keeping its scroll position.
      format.turbo_stream do
        flash[:notice] = notice
        render turbo_stream: turbo_stream.action(:redirect, url_from(request.referer) || account_path(@account))
      end
    end
  end

  private
    # Whether `update` saved the account, for controllers that save more after it.
    def account_updated?
      @account_updated.present?
    end

    def logo_choice
      params.dig(:account, :logo_choice)
    end

    def alert_logo_not_applied
      flash[:alert] = t("accounts.update.logo_not_applied")
    end

    # The account the 422 form renders when the exception carried none.
    #
    # `accountable_attributes` is defaulted the way `create_and_sync` defaults
    # it. `accountable_type=` only writes the type column: the accountable
    # object itself is built as a side effect of `accountable_attributes=` or
    # of `subtype=`. A submission that names neither -- a loan form whose
    # nested fields are all blank, say -- rebuilt an account with a nil
    # `accountable`, and the form came back without any of the type's own
    # inputs, which is the opposite of what this rescue exists to do.
    def rebuilt_account_from_submission
      attributes = account_params.except(:return_to, :opening_balance_date)
      attributes[:accountable_attributes] ||= {}
      Current.family.accounts.build(attributes)
    end

    def set_link_options
      account_type_name = accountable_type.name

      # Get all available provider configs dynamically for this account type
      @provider_configs = Provider::Factory.connection_configs_for_account_type(
        account_type: account_type_name,
        family: Current.family
      )
    end

    def accountable_type
      controller_name.classify.constantize
    end

    def set_account
      @account = Current.user.accessible_accounts.find(params[:id])
    end

    def set_manageable_account
      @account = Current.user.accessible_accounts.find(params[:id])
      require_account_permission!(@account)
    end

    def account_params
      params.require(:account).permit(
        :name, :balance, :subtype, :currency, :accountable_type, :return_to,
        :opening_balance_date,
        :institution_name, :institution_domain, :notes, :exclude_from_reports,
        :enable_category_matcher, :cost_basis_method, :logo,
        accountable_attributes: self.class.permitted_accountable_attributes
      )
    end
end
