# Who in the family an account is shared with, as its owner sets it.
class Account::Sharing
  attr_reader :account

  def initialize(account)
    @account = account
  end

  def eligible_members
    account.family.users.where.not(id: account.owner_id).where(active: true)
  end

  # Each of +members+ has a user_id, shared and permission. Members left out
  # keep what they have, and unknown ones are ignored.
  def update(members)
    AccountShare.transaction do
      members.each do |member_params|
        user = eligible_members.find_by(id: member_params[:user_id])
        next unless user

        share = account.account_shares.find_by(user: user)

        if ActiveModel::Type::Boolean.new.cast(member_params[:shared])
          permission = AccountShare::PERMISSIONS.include?(member_params[:permission]) ? member_params[:permission] : (share&.permission || "read_only")
          if share
            share.update!(permission: permission)
          else
            account.account_shares.create!(user: user, permission: permission, include_in_finances: true)
          end
        elsif share
          share.destroy!
        end
      end
    end
  end
end
