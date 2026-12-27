# Changes how a user signs in, by the rules of the web's security pages.
module User::AccountSecurity
  extend ActiveSupport::Concern

  class MfaSetupRefused < StandardError
    # :already_enabled, :invalid_password, :code_already_used or :invalid_code
    attr_reader :reason

    def initialize(reason)
      @reason = reason
      super("MFA setup refused: #{reason}")
    end
  end

  # Ends every session but kept_session, and every sign-in with OAuth (see
  # revoke_oauth_access).
  # @param attributes password, password_confirmation and, as password_challenge,
  #   the current password
  # @return [Boolean] false when refused, with the reasons in errors
  def change_password(attributes, request:, actor: self, kept_session: nil)
    # has_secure_password ignores a blank password, so update would succeed without a change.
    if attributes[:password].blank?
      errors.add(:password, :blank)
      return false
    end

    # The current-password check is skipped when password_challenge is nil, and a
    # JSON null or a bare form key without "=" both arrive as nil.
    challenge = attributes[:password_challenge].to_s
    transaction do
      next false unless update(attributes.merge(password_challenge: challenge))

      SecurityAuditLog.log_password_changed!(user: self, request: request, actor: actor)
      # A stolen or shared cookie must not outlive a password change (CWE-613).
      sessions.where.not(id: kept_session&.id).destroy_all

      true
    end
  end

  # The web and the app may set up the second factor at the same time, each with
  # a copy of the user of its own. So every step locks and reads the user again.

  # Keeps a secret that was prepared before.
  # @return [Boolean] false when the second factor is on
  def prepare_mfa_setup!
    with_lock do
      next false if otp_required?

      setup_mfa! if otp_secret.blank?
      true
    end
  end

  # Leaves a second factor that is on alone.
  def discard_mfa_setup!
    with_lock { disable_mfa! unless otp_required? }
  end

  # Turns on the second factor that prepare_mfa_setup! prepared.
  # @return [Array<String>] the backup codes, which cannot be read again
  # @raise [MfaSetupRefused] with the prepared secret still in place
  def confirm_mfa_setup!(password:, code:, request:, actor: self)
    with_lock do
      raise MfaSetupRefused, :already_enabled if otp_required?
      raise MfaSetupRefused, :invalid_password unless authenticate(password)

      case verify_otp(code)
      when :replayed then raise MfaSetupRefused, :code_already_used
      when :invalid then raise MfaSetupRefused, :invalid_code
      end

      enable_mfa!.tap do
        SecurityAuditLog.log_mfa_enabled!(user: self, request: request, actor: actor)
      end
    end
  end

  # @return [Boolean] false for a wrong password
  def turn_off_mfa(password:, request:, actor: self)
    is_turned_off = with_lock do
      next false unless authenticate(password)

      disable_mfa!
      true
    end
    return false unless is_turned_off

    # Log-and-continue, not transactional: a security control the user is
    # actively trying to turn off (e.g. because they believe it's
    # compromised) shouldn't stay on just because the audit write failed.
    # Mirrors Settings::ApiKeysController#destroy.
    begin
      SecurityAuditLog.log_mfa_disabled!(user: self, request: request, actor: actor)
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.error("[Mfa] Failed to write audit log for disabled MFA (user #{id}): #{e.message}")
    end

    true
  end

  # The last identity of a user without a password is the only way to sign in.
  def can_disconnect_sso_identity?
    oidc_identities.count > 1 || has_local_password?
  end

  # @return [Boolean] false when the user could not sign in anymore
  def disconnect_sso_identity(identity, request:)
    is_disconnected = with_lock { can_disconnect_sso_identity? && identity.destroy! }
    return false unless is_disconnected

    SsoAuditLog.log_unlink!(user: self, provider: identity.provider, request: request)
    true
  end
end
