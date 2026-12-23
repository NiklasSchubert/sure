# frozen_string_literal: true

# The web's Quick Categorize wizard: uncategorized transactions in groups of
# similar ones, each group given a category at once.
class Api::V1::TransactionCategorizationsController < Api::V1::BaseController
  MAX_GROUPS = 20
  DEFAULT_GROUPS = 10
  # Also what one request may categorize. The rest of a larger group is listed
  # again once these have a category.
  MAX_TRANSACTIONS = 100
  # Beyond any real number of groups, but within an array index
  MAX_OFFSET = 1_000_000
  TRANSACTION_TYPES = %w[income expense].freeze

  before_action :ensure_read_scope, only: %i[show matches]
  before_action :ensure_write_scope, only: %i[create undo]

  # GET /api/v1/transactions/categorize
  def show
    limit = integer_param(:limit, default: DEFAULT_GROUPS).clamp(1, MAX_GROUPS)
    offset = integer_param(:offset, default: 0).clamp(0, MAX_OFFSET)
    groups = Transaction::Grouper.strategy.call(annotatable_entries, limit: limit + 1, offset: offset)

    @groups = groups.first(limit)
    @has_more = groups.size > limit
    @can_create_rules = !current_resource_owner.guest?
    @uncategorized_count = quick_categorizer.uncategorized_count
    @recent_category_ids = Category.recently_used_for(family: family).pluck(:id)
    preload_shown_accounts(@groups)
  end

  # GET /api/v1/transactions/categorize/matches
  #
  # What a rule with this text would match among the uncategorized transactions.
  def matches
    text = params[:grouping_key]
    return render_validation_error("grouping_key is required") unless storable_text?(text)
    return render_invalid_type unless params[:transaction_type].in?(TRANSACTION_TYPES)

    text = text.strip
    @group = Transaction::Grouper::Group.new(
      grouping_key: text,
      display_name: text,
      entries: Entry.uncategorized_matching(annotatable_entries, text, params[:transaction_type]),
      merchant: nil,
      transaction_type: params[:transaction_type]
    )
    preload_shown_accounts([ @group ])
  end

  # POST /api/v1/transactions/categorize
  def create
    return if create_rule? && !reject_guest_writes!
    return render_validation_error("transaction_ids must be an array of 1 to #{MAX_TRANSACTIONS} transaction ids") unless valid_transaction_ids?
    return render_validation_error("Unknown category id") unless category
    return render_validation_error("grouping_key is required to create a rule") if create_rule? && !storable_text?(categorization_params[:grouping_key])
    return render_invalid_type if create_rule? && !categorization_params[:transaction_type].in?(TRANSACTION_TYPES)

    snapshots = quick_categorizer.categorize_uncategorized!(transaction_ids, category)
    @categorized_ids = snapshots.pluck("id")
    @skipped_ids = transaction_ids - @categorized_ids
    @rule = create_rule if create_rule? && snapshots.any?
    @rule_failed = create_rule? && snapshots.any? && @rule.nil?
    @undo_token = undo_token(snapshots) if snapshots.any?
    @uncategorized_count = quick_categorizer.uncategorized_count
  rescue ActiveRecord::RecordInvalid, ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout => e
    render_refused("categorize_failed", "The transactions could not be categorized", e)
  end

  # POST /api/v1/transactions/categorize/undo
  def undo
    undo = Transaction::CategorizationUndo.from_token(
      params[:undo_token].to_s, user: current_resource_owner, entries: annotatable_entries
    )
    @result = undo.apply!
    @uncategorized_count = quick_categorizer.uncategorized_count
  rescue Transaction::CategorizationUndo::InvalidTokenError
    render_refused("undo_expired", "This can no longer be undone")
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed, ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout => e
    render_refused("undo_failed", "The categorization could not be undone", e)
  end

  private

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def family
      current_resource_owner.family
    end

    def annotatable_entries
      family.entries.joins(:account).merge(Account.annotatable_by(current_resource_owner))
    end

    def integer_param(key, default:)
      value = params[key]
      (Integer(value, 10, exception: false) if value.is_a?(String)) || default
    end

    def quick_categorizer
      @quick_categorizer ||= Transaction::QuickCategorizer.new(family, annotatable_entries)
    end

    def categorization_params
      @categorization_params ||= params.expect(
        categorization: [ :category_id, :create_rule, :grouping_key, :transaction_type, transaction_ids: [] ]
      )
    end

    def create_rule?
      ActiveModel::Type::Boolean.new.cast(categorization_params[:create_rule]) || false
    end

    def transaction_ids
      @transaction_ids ||= Array(categorization_params[:transaction_ids]).map(&:to_s).map(&:downcase).uniq
    end

    def valid_transaction_ids?
      transaction_ids.size.between?(1, MAX_TRANSACTIONS) && transaction_ids.all? { |id| valid_uuid?(id) }
    end

    def category
      id = categorization_params[:category_id]
      @category ||= family.categories.find_by(id: id) if valid_uuid?(id)
    end

    def storable_text?(text)
      text.is_a?(String) && DatabaseTextValidator.acceptable?(text) && text.present?
    end

    # The categories are saved by now, so a failure must not look like theirs.
    def create_rule
      Rule.create_from_grouping(
        family,
        categorization_params[:grouping_key].strip,
        category,
        transaction_type: categorization_params[:transaction_type]
      )
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.error("The rule could not be created: #{e.message}")
      nil
    end

    def undo_token(snapshots)
      Transaction::CategorizationUndo.token_for(
        user: current_resource_owner, category: category, snapshots: snapshots, rule: @rule
      )
    end

    def preload_shown_accounts(groups)
      shown = groups.flat_map { |group| group.entries.first(MAX_TRANSACTIONS) }
      ActiveRecord::Associations::Preloader.new(records: shown, associations: :account).call
    end

    def render_invalid_type
      render_validation_error("transaction_type must be one of: #{TRANSACTION_TYPES.join(", ")}")
    end

    def render_refused(code, message, error = nil)
      Rails.logger.error("#{message}: #{error.message}") if error
      render_json({ error: code, message: message, errors: [ message ] }, status: :unprocessable_entity)
    end
end
