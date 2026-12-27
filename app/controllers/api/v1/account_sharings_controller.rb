# frozen_string_literal: true

# Who an account is shared with. Its owner manages that; a member it is shared
# with only decides whether it counts in their own finances.
class Api::V1::AccountSharingsController < Api::V1::BaseController
  include Api::V1::AccountLookup

  before_action :ensure_read_scope, only: :show
  before_action :ensure_write_scope, except: :show
  before_action :set_account
  before_action :ensure_owner, only: :update

  # GET /api/v1/accounts/:account_id/sharing
  def show
    render_sharing
  end

  # PATCH /api/v1/accounts/:account_id/sharing
  def update
    members = params.permit(members: %i[user_id shared permission])[:members]
    return render_validation_error(I18n.t("api.accounts.invalid_members")) unless valid_members?(members)

    sharing.update(members)
    render_sharing
  end

  # PATCH /api/v1/accounts/:account_id/sharing/finance_inclusion
  def finance_inclusion
    include_in_finances = params[:include_in_finances]
    unless include_in_finances.in?([ true, false ])
      return render_validation_error("include_in_finances must be true or false")
    end

    own_share = @account.account_shares.find_by(user: current_resource_owner)
    return render_validation_error(I18n.t("api.accounts.own_account")) unless own_share

    own_share.update!(include_in_finances: include_in_finances)
    render_sharing
  end

  private

    def sharing
      @sharing ||= Account::Sharing.new(@account)
    end

    def ensure_owner
      return if AccountPolicy.new(current_resource_owner, @account).manage_sharing?

      render_json({ error: "forbidden", message: I18n.t("account_sharings.update.not_owner") }, status: :forbidden)
    end

    def valid_members?(members)
      members.is_a?(Array) && members.all? do |member|
        member[:shared].in?([ true, false ]) &&
          (member[:permission].nil? || AccountShare::PERMISSIONS.include?(member[:permission]))
      end
    end

    def render_sharing
      shares = @account.account_shares.reload.index_by(&:user_id)
      is_owner = AccountPolicy.new(current_resource_owner, @account).manage_sharing?
      own_share = shares[current_resource_owner.id]

      render_json({
        owner_name: @account.owner&.display_name,
        can_manage: is_owner,
        permission: @account.permission_for(current_resource_owner),
        include_in_finances: own_share&.include_in_finances,
        permissions: AccountShare::PERMISSIONS,
        members: is_owner ? sharing.eligible_members.map { |member| member_json(member, shares[member.id]) } : []
      })
    end

    def member_json(member, share)
      { user_id: member.id, name: member.display_name, shared: share.present?, permission: share&.permission }
    end
end
