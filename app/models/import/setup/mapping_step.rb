# frozen_string_literal: true

# Where the values of one column go, one Import::Mapping per value.
class Import::Setup::MappingStep
  NAMES = {
    Import::CategoryMapping => "categories",
    Import::TagMapping => "tags",
    Import::AccountMapping => "accounts",
    Import::AccountTypeMapping => "account_types"
  }.freeze

  Option = Data.define(:id, :name, :parent_name)

  attr_reader :mapping_class

  def initialize(import:, mapping_class:, user:)
    @import = import
    @mapping_class = mapping_class
    @user = user
  end

  def name
    NAMES.fetch(mapping_class)
  end

  def mappings
    @mappings ||= mapping_class.for_import(import).includes(:mappable).sort_by { |mapping| mapping.key.to_s }
  end

  def rows_count_of(mapping)
    rows_counts.fetch(mapping.key.to_s, 0)
  end

  # Whether the import cannot be published before this one is chosen.
  def open?(mapping)
    case name
    when "accounts" then mapping.mappable ? writable_account_ids.exclude?(mapping.mappable_id) : !mapping.creatable?
    when "account_types" then mapping.value.blank?
    else !creates_records? && mapping.creatable?
    end
  end

  # Whether this user may have the import create what a value names.
  def creates_records?
    case name
    when "accounts" then true
    when "account_types" then false
    else !user.guest?
    end
  end

  # What a value can go to. Account types are named by their key.
  def options
    @options ||= case name
    when "categories" then category_options
    when "tags" then import.family.tags.alphabetically.map { |tag| option(tag) }
    when "accounts" then selectable_accounts.alphabetically.map { |account| option(account) }
    else Accountable::TYPES.map { |type| Option.new(id: type, name: type, parent_name: nil) }
    end
  end

  # The target as far as the user may know it.
  def target_of(mapping)
    return mapping.value.presence && Option.new(id: mapping.value, name: mapping.value, parent_name: nil) if name == "account_types"
    return if mapping.mappable.nil?
    return if name == "accounts" && !mapping.mappable.shared_with?(user)

    option(mapping.mappable)
  end

  # @raise [Import::Setup::Refused]
  def choose!(mapping, target_id:, create:)
    if target_id.present? && options.none? { |option| option.id == target_id }
      raise Import::Setup::Refused.new("unknown_target", "The value cannot go there")
    end

    if name == "account_types"
      mapping.choose!(mappable_id: nil, value: target_id)
    else
      mapping.choose!(mappable_id: create ? Import::Mapping::CREATE_NEW_KEY : target_id)
    end
  end

  private

    attr_reader :import, :user

    def option(record, parent_name: nil)
      Option.new(id: record.id, name: record.name, parent_name: parent_name)
    end

    def category_options
      Category::Group.for(import.family.categories).flat_map do |group|
        [ option(group.category) ] + group.subcategories.map { |category| option(category, parent_name: group.category.name) }
      end
    end

    # Publishing refuses accounts the user cannot write to
    def selectable_accounts
      import.family.accounts.manual.where(id: writable_account_ids)
    end

    def writable_account_ids
      @writable_account_ids ||= import.family.accounts.writable_by(user).pluck(:id).to_set
    end

    def rows_counts
      @rows_counts ||= case name
      when "categories" then import.rows.group(:category).count.transform_keys(&:to_s)
      when "accounts" then import.rows.group(:account).count.transform_keys(&:to_s)
      when "account_types" then import.rows.group(:entity_type).count.transform_keys(&:to_s)
      else import.rows.flat_map(&:tags_list).tally
      end
    end
end
