# frozen_string_literal: true

# Pending invitations to the household. Whoever holds the link of one can join,
# so not even reading them is open to API keys.
class Api::V1::FamilyInvitationsController < Api::V1::BaseController
  include Api::V1::SettingChanges, Api::V1::MobileAppOnly, Api::V1::HouseholdAccess

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, except: :index
  before_action :ensure_mobile_app
  before_action :ensure_household_shown, only: :index
  before_action :ensure_household_admin, except: :index

  # GET /api/v1/family_invitations
  def index
    render_json({
      family_invitations: family.invitations.pending.order(:created_at).map { |invitation| invitation_json(invitation) },
      offered_roles: offered_roles
    })
  end

  # POST /api/v1/family_invitations
  def create
    require_text(params, %i[emails])
    require_choice(params, :role, Invitation::ROLES)
    invitations = BulkInvitation.new(
      family: family, inviter: current_resource_owner, role: params[:role], emails: params[:emails], self_hosted: self_hosted?
    )
    refusal = refusal_of(invitations)
    return render_validation_error(refusal) if refusal

    invitations.process
    render_json({ results: invitations.results.map(&:to_h) })
  end

  # DELETE /api/v1/family_invitations/:id
  def destroy
    raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

    family.invitations.find(params[:id]).destroy!
    head :no_content
  end

  private

    def refusal_of(invitations)
      return t("invitations.bulk_create.too_many", max: BulkInvitation::MAX_BULK_INVITES) if invitations.over_limit?
      return t("invitations.bulk_create.no_emails") if invitations.emails.empty?

      roles = invitations.emails.one? ? Invitation::ROLES : BulkInvitation::ROLES
      t("invitations.bulk_create.invalid_role") unless roles.include?(params[:role])
    end

    def invitation_json(invitation)
      {
        id: invitation.id,
        email: invitation.email,
        role: invitation.role,
        expires_at: invitation.expires_at.iso8601,
        url: (accept_invitation_url(invitation.token) if self_hosted?)
      }
    end

    # The web's form offers guests only where the intro layout is switched on
    def offered_roles
      return [] unless current_resource_owner.admin?

      FeatureFlags.intro_ui? ? Invitation::ROLES : Invitation::ROLES - [ "guest" ]
    end
end
