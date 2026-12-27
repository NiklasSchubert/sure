# A name that stands for one of the family's merchants, wherever a bank or the AI
# reports it: remembered from a merge, a rule the user wrote, or a known spelling of a
# brand (Merchant::BrandMatcher).
class MerchantAlias < ApplicationRecord
  # From the most to the least specific, the order in which they decide
  MATCH_KINDS = %w[exact starts_with contains].freeze
  ORIGINS = %w[merge user brand].freeze
  MAX_NAME_LENGTH = 255
  # A single character within a name would match nearly everything
  MIN_PART_LENGTH = 2

  belongs_to :family
  belongs_to :merchant

  enum :match_kind, MATCH_KINDS.index_by(&:itself), scopes: false, instance_methods: false, validate: true
  enum :origin, ORIGINS.index_by(&:itself), scopes: false, instance_methods: false, validate: true

  validates_with DatabaseTextValidator, attributes: %i[name]
  validates :name, length: { maximum: MAX_NAME_LENGTH }, if: :storable_name?
  validate :name_present_and_free, if: :storable_name?
  validate :name_long_enough, if: :storable_name?
  validate :merchant_available_to_family

  before_validation :normalize_name, if: :storable_name?
  before_destroy :keep_apart_from_now_on, if: :from_brand?

  scope :in_list_order, -> { includes(:merchant).references(:merchant).order("LOWER(merchants.name)", :normalized_name, :id) }

  # The aliases a user may know about: merchants that are only on accounts hidden
  # from them would give away what is there. So would known spellings of brands, which
  # nobody wrote down but were found in transactions.
  scope :visible_to, ->(user) {
    on_no_transaction = where.not(merchant_id: user.family.assigned_merchants.select(:id))
    of_visible_merchants = on_no_transaction.or(where(merchant_id: user.family.available_merchants_for(user).select(:id)))
    of_visible_merchants.merge(where.not(origin: "brand").or(reported_to(user)))
  }

  scope :reported_to, ->(user) {
    transactions = Transaction.joins(:entry).where(entries: { account_id: user.family.accounts.accessible_by(user).select(:id) })
    matches = DataEnrichment.where(
      enrichable_type: "Transaction", enrichable_id: transactions.select(:id), attribute_name: "merchant_id",
      source: Transaction::MerchantMatch::SOURCE
    )
    names = user.family.assigned_merchants_for(user).pluck(:name).map { |name| normalize(name) }
    where("merchant_aliases.id::text IN (?)", matches.select(Arel.sql("data_enrichments.metadata->>'alias_id'"))).or(where(normalized_name: names))
  }

  class << self
    # Unlike the search for similar names, only evens out what looks the same: case,
    # full and half width, and spaces. Umlauts and Japanese stay as they are.
    def normalize(name)
      name.to_s.unicode_normalize(:nfkc).downcase(:fold).squish
    end

    # Runs in the transaction of the merge, before the merged merchants are deleted.
    def remember_merge!(family, sources:, target:)
      aliases = family.merchant_aliases
      aliases.where(merchant: sources).update_all(merchant_id: target.id, updated_at: Time.current)
      # Merging into it says that this name is wanted, whatever it was merged into before
      aliases.where(origin: %w[merge brand], normalized_name: normalize(target.name)).delete_all

      names = sources.map(&:name).uniq { |name| normalize(name) }
      merged = names.map do |name|
        {
          family_id: family.id, merchant_id: target.id, name: name, normalized_name: normalize(name),
          match_kind: "exact", origin: "merge"
        }
      end
      aliases.where(origin: "brand", normalized_name: merged.pluck(:normalized_name)).update_all(origin: "merge")
      upsert_all(merged, unique_by: %i[family_id match_kind normalized_name], update_only: %i[merchant_id])
    end
  end

  # Changing a remembered merge makes it a rule of the user. Saving it as it is does
  # not, as rules would no longer apply to the merchant it leads to.
  def assign_by_user(attributes)
    assign_attributes(attributes)
    self.origin = "user" if new_record? || changed?
  end

  # @return [Boolean] false with errors, also when another request just took the name
  def save_if_free
    save
  rescue ActiveRecord::RecordNotUnique
    errors.add(:name, :taken)
    false
  end

  def from_user?
    origin == "user"
  end

  def from_brand?
    origin == "brand"
  end

  def matches?(normalized)
    case match_kind
    when "exact" then normalized == normalized_name
    when "starts_with" then normalized.start_with?(normalized_name)
    when "contains" then normalized.include?(normalized_name)
    end
  end

  # Also gives matched transactions their original merchants back.
  #
  # @return [Integer] how many transactions changed
  def undo_and_destroy!(user)
    transaction do
      changed = existing_transactions(user).undo!
      destroy!
      changed
    end
  end

  # The merchants the user may choose, and the current one.
  def selectable_merchants(user)
    family.assignable_merchants_for(user).or(Merchant.where(id: merchant_id_was))
  end

  def description
    I18n.t("merchant_aliases.descriptions.#{match_kind}", name: name)
  end

  def existing_transactions(user)
    MerchantAlias::ExistingTransactions.new(self, user: user)
  end

  private
    def storable_name?
      DatabaseTextValidator.acceptable?(name)
    end

    def normalize_name
      self.normalized_name = self.class.normalize(name)
    end

    def name_present_and_free
      return errors.add(:name, :blank) if normalized_name.blank?

      same = self.class.where(family_id: family_id, match_kind: match_kind, normalized_name: normalized_name).where.not(id: id)
      errors.add(:name, :taken) if same.exists?
    end

    def name_long_enough
      return if match_kind == "exact" || normalized_name.blank? || normalized_name.length >= MIN_PART_LENGTH

      errors.add(:name, :too_short, count: MIN_PART_LENGTH)
    end

    # Or the next search for brands would bring it back
    def keep_apart_from_now_on
      brands = Merchant::BrandCatalogue.identify(name)&.brands.to_a
      RejectedMerchantMerge.remember!(family, name, merchant.name, *brands.map(&:name))
    end

    def merchant_available_to_family
      return if merchant.nil? || merchant.is_a?(ProviderMerchant) || merchant.family_id == family_id

      errors.add(:merchant, :invalid)
    end
end
