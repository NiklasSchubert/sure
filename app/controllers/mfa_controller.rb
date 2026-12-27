class MfaController < ApplicationController
  include WebauthnRelyingParty, DemoMfaRestriction

  layout :determine_layout
  skip_authentication only: [ :verify, :verify_code, :webauthn_options, :verify_webauthn ]
  # Completing the sign-in rotates the Rails session, so a repeat submit of the
  # code form carries a token that no longer verifies. Without a pending
  # sign-in verify_code only redirects, which leaves the token nothing to
  # protect. One predicate on purpose: passed as separate `only:` and `if:`
  # options, each would skip the check on its own.
  skip_forgery_protection if: :code_submit_without_pending_sign_in?
  before_action :require_mfa_enrollment_allowed, only: [ :new, :create ]
  before_action :require_local_password, only: [ :new, :create, :disable ]

  def new
    redirect_to root_path unless Current.user.prepare_mfa_setup!
  end

  def create
    confirm_setup
  rescue ActiveRecord::RecordInvalid, ActiveRecord::ActiveRecordError
    redirect_to new_mfa_path, alert: t(".setup_failed")
  end

  def verify
    @user = User.find_by(id: session[:mfa_user_id])

    if @user.nil?
      redirect_to new_session_path
    end
  end

  def verify_code
    @user = User.find_by(id: session[:mfa_user_id])

    # No sign-in is pending, so there is no code to check. A repeat submit of
    # the form lands here once the first one has completed the sign-in:
    # root_path then shows the app. Without a session (a stale code page) it
    # sends the browser to the sign-in page, or to registration on a
    # self-hosted instance with no users.
    return redirect_to root_path if @user.nil?

    # Check before verify_otp? — a backup code is single-use and gets consumed
    # by verification, so a deactivated user shouldn't be able to burn one on
    # a login attempt that was always going to be rejected.
    if !@user.active?
      session.delete(:mfa_user_id)
      redirect_to new_session_path, alert: t("sessions.create.account_deactivated")
    elsif @user.verify_otp?(params[:code])
      if complete_mfa_sign_in(@user)
        redirect_to root_path
      else
        redirect_to new_session_path, alert: t("sessions.create.account_deactivated")
      end
    else
      flash.now[:alert] = t(".invalid_code")
      render :verify, status: :unprocessable_entity
    end
  end

  def webauthn_options
    @user = User.find_by(id: session[:mfa_user_id])

    unless @user&.webauthn_enabled?
      return render json: { error: t(".unavailable") }, status: :unprocessable_entity
    end

    options = webauthn_relying_party.options_for_authentication(
      allow: @user.webauthn_credentials.pluck(:credential_id),
      user_verification: "preferred"
    )
    session[:webauthn_authentication_challenge] = options.challenge

    render json: options
  end

  def verify_webauthn
    @user = User.find_by(id: session[:mfa_user_id])
    challenge = session.delete(:webauthn_authentication_challenge)

    unless @user&.webauthn_enabled? && challenge.present?
      return render json: { error: t(".invalid_credential") }, status: :unprocessable_entity
    end

    # Check before verifying/consuming the credential (sign_count gets
    # bumped below) — a deactivated user shouldn't be able to spend a
    # WebAuthn assertion on a login that was always going to be rejected.
    unless @user.active?
      session.delete(:mfa_user_id)
      return render json: { error: t("sessions.create.account_deactivated") }, status: :unauthorized
    end

    credential = WebAuthn::Credential.from_get(
      webauthn_credential_payload,
      relying_party: webauthn_relying_party
    )
    stored_credential = @user.webauthn_credentials.find_by(credential_id: credential.id)

    unless stored_credential
      return render json: { error: t(".invalid_credential") }, status: :unprocessable_entity
    end

    stored_credential.with_lock do
      credential.verify(
        challenge,
        public_key: stored_credential.public_key,
        sign_count: stored_credential.sign_count,
        user_presence: true
      )

      stored_credential.update!(
        sign_count: credential.sign_count,
        last_used_at: Time.current
      )
    end
    unless complete_mfa_sign_in(@user)
      return render json: { error: t(".invalid_credential") }, status: :unprocessable_entity
    end

    render json: { redirect_url: root_path }
  rescue WebAuthn::Error, ActionController::BadRequest, ActionController::ParameterMissing
    render json: { error: t(".invalid_credential") }, status: :unprocessable_entity
  end

  def disable
    unless Current.user.turn_off_mfa(password: params[:password], request: request, actor: Current.true_user)
      redirect_to settings_security_path, alert: t(".invalid_password")
      return
    end

    redirect_to settings_security_path, notice: t(".success")
  rescue ActiveRecord::RecordInvalid
    redirect_to settings_security_path, alert: t(".failure")
  end

  private

    def confirm_setup
      @backup_codes = Current.user.confirm_mfa_setup!(
        password: params[:password], code: params[:code], request: request, actor: Current.true_user
      )
      render :backup_codes
    rescue User::MfaSetupRefused => refusal
      # A duplicate submit of the enrollment form lands here after the first one
      # already enabled MFA.
      return redirect_to root_path if refusal.reason == :already_enabled

      # A wrong password or a code used twice must not throw away the secret the
      # user is midway through setting up.
      Current.user.discard_mfa_setup! if refusal.reason == :invalid_code
      redirect_to new_mfa_path, alert: t("mfa.create.#{refusal.reason}")
    end

    # A user who signs in through an identity provider has no local password to
    # confirm with, so these pages are closed to them rather than left as a
    # dead end. GET /mfa/new matters as much as the writes: it calls setup_mfa!
    # and would strand an otp_secret they could never finish wiring up.
    def require_local_password
      return if Current.user.has_local_password?

      redirect_to settings_security_path, alert: t("mfa.local_password_required")
    end

    def code_submit_without_pending_sign_in?
      action_name == "verify_code" && session[:mfa_user_id].blank?
    end

    def determine_layout
      if action_name.in?(%w[webauthn_options verify_webauthn])
        false
      elsif action_name.in?(%w[verify verify_code])
        "auth"
      else
        "settings"
      end
    end

    def complete_mfa_sign_in(user)
      # The OIDC callback stores sso_login_provider before parking the user
      # here; a local first factor clears it (see begin_mfa_handoff), so its
      # presence is what tells the two flows apart.
      came_from_oidc = session[:sso_login_provider].present?
      # Cleared up front, as PasskeySessionsController does: a rejected user
      # mints no session, so the rotation never runs to clear it for us.
      session.delete(:mfa_user_id)
      # Set only after a password check: a password change since then ends this sign-in.
      password_fingerprint = session.delete(:mfa_password_fingerprint)

      @session = create_session_for(user, preserve_oidc_handoff: came_from_oidc, password_fingerprint: password_fingerprint)
      return false unless @session

      true
    end
end
