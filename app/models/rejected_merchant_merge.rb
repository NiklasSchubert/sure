# Two names, one of them possibly a brand's, that the family said are not the same
# merchant. Kept by name, as a bank reports it again after the merchant is gone, and
# as it was written, so that answers outlast a change of Merchant::NameKey.
class RejectedMerchantMerge < ApplicationRecord
  belongs_to :family

  validates :name, :other_name, presence: true

  class << self
    def remember!(family, name, *other_names)
      rows = other_names.map { |other_name| [ name, other_name ].sort }.uniq
        .map { |first, second| { family_id: family.id, name: first, other_name: second } }
      insert_all(rows, unique_by: %i[family_id name other_name]) if rows.any?
    end

    # The same whichever name comes first. Store numbers do not count, unless they are
    # all that differs: then the answer is about this one store.
    def pair(name, other_name)
      names = [ name, other_name ]
      keys = names.map { |one| Merchant::NameKey.key(one) }
      are_keys_distinct = keys.uniq.many? && keys.all?(&:present?)
      (are_keys_distinct ? keys : names.map { |one| MerchantAlias.normalize(one) }).sort
    end
  end
end
