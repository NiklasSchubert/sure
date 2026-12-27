# frozen_string_literal: true

# What a user may do with an import, by the rules of the web's import pages.
class ImportPolicy < ApplicationPolicy
  def show?
    record.viewable_by?(user)
  end

  # Whether the user may do anything but look at it.
  def change?
    writes_forbidden_configuration = user.guest? && record.family_config?
    statement = record.account_statement
    !writes_forbidden_configuration && (statement.nil? || statement.manageable_by?(user))
  end

  def update?
    change? && record.editable_by?(user) && !record.configuration_locked?
  end

  def publish?
    writable? && !adds_forbidden_labels?
  end

  # Reverting and deleting an import destroys the accounts it created. Others
  # than guests may do that whoever owns these.
  def destroy?
    writable? && (!user.guest? || record.created_accounts_writable_by?(user))
  end

  def writable?
    change? && record.accounts_writable_by?(user)
  end

  # Categories and tags belong to the family's configuration.
  def adds_forbidden_labels?
    user.guest? && record.creates_categories_or_tags?
  end
end
