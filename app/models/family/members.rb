module Family::Members
  extend ActiveSupport::Concern

  # @return [Symbol] :member_removed, or why the member stays
  def remove_member(member, by:)
    return :cannot_remove_self if member == by
    return :member_owns_other_family_data if member.owned_accounts.where.not(family_id: id).exists?
    return :member_removal_failed unless member.destroy

    # Also destroy the invitation associated with this user for this family
    invitations.find_by(email: member.email)&.destroy
    :member_removed
  end
end
