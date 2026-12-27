# frozen_string_literal: true

# Creates, changes, deletes and merges merchants by the web's rules. It also
# answers the list, because editing needs more than the list used to contain.
class Api::V1::MerchantChangesController < Api::V1::MerchantsController
  HEX_COLOR = /\A#[0-9A-Fa-f]{6}\z/
  SOURCES_NOT_FOUND = "Some of the merchants to merge were not found"
  private_constant :HEX_COLOR, :SOURCES_NOT_FOUND

  # Wrapped, any JSON body would look like a single merchant to create
  wrap_parameters false

  before_action :ensure_write_scope, except: :index
  before_action :reject_guest_writes!, except: :index
  before_action :set_merchant, only: %i[update destroy]

  # POST /api/v1/merchants
  def create
    is_csv_import = params[:file].present? || !params.key?(:merchant)
    return super if is_csv_import

    attributes = merchant_params
    problem = problem_with(attributes)
    return render_unprocessable(problem) if problem

    merchant = family.merchants.new(attributes)
    if merchant.save
      render_json(merchant_json(merchant), status: :created)
    else
      render_unprocessable(*merchant.errors.full_messages)
    end
  rescue ActiveRecord::RecordNotUnique
    render_name_taken
  end

  # PATCH /api/v1/merchants/:id
  def update
    attributes = merchant_params
    problem = problem_with(attributes)
    return render_unprocessable(problem) if problem

    render_json(merchant_json(save_changes(attributes)))
  rescue ActiveRecord::RecordInvalid => e
    render_record_error(e)
  rescue ActiveRecord::RecordNotUnique
    render_name_taken
  end

  # DELETE /api/v1/merchants/:id
  def destroy
    if @merchant.is_a?(ProviderMerchant)
      Merchant.transaction { @merchant.unlink_from_family(family) }
    else
      @merchant.destroy!
    end
    head :no_content
  rescue ActiveRecord::InvalidForeignKey
    render_unprocessable("The merchant was used again meanwhile")
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed => e
    render_record_error(e)
  end

  # POST /api/v1/merchants/merge
  def merge
    target = find_merchant(params[:target_id])
    return render_unprocessable("Target merchant not found") unless target

    source_ids = Array.wrap(params[:source_ids]).uniq
    return render_unprocessable("Select at least one merchant to merge") if source_ids.empty?

    sources = source_ids.map { |id| find_merchant(id) }.uniq
    return render_unprocessable(SOURCES_NOT_FOUND) if sources.include?(nil)
    return render_unprocessable("The target cannot also be merged") if sources.include?(target)

    Merchant::Merger.new(family: family, target_merchant: target, source_merchants: sources).merge!
    render_json(merchant_json(target.reload))
  rescue Merchant::Merger::RecurringSeriesConflictError => e
    render_unprocessable(e.message, code: "recurring_series_conflict")
  rescue ActiveRecord::RecordNotFound, ActiveRecord::InvalidForeignKey, Merchant::Merger::UnauthorizedMerchantError
    # Another request deleted one of them meanwhile
    render_unprocessable(SOURCES_NOT_FOUND)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotDestroyed => e
    render_record_error(e)
  end

  private

    def family
      current_resource_owner.family
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_merchant
      @merchant = find_merchant(params[:id])
      return if @merchant

      render_json({ error: "not_found", message: "Merchant not found" }, status: :not_found)
    end

    # The merchants the list contains
    def find_merchant(id)
      return unless id.is_a?(String) && valid_uuid?(id)

      family.assignable_merchants_for(current_resource_owner).find_by(id: id)
    end

    def merchant_params
      params.expect(merchant: %i[name color website_url]).tap do |attributes|
        # The model would replace a blank color with a random one
        attributes.delete(:color) if attributes[:color].blank?
      end
    end

    # What the models would silently correct or ignore
    def problem_with(attributes)
      return "Name can't be blank" if attributes.key?(:name) && attributes[:name].blank?

      "Color must be a hex color such as #4da568" if attributes.key?(:color) && !attributes[:color].to_s.match?(HEX_COLOR)
    end

    # Other families share a provider merchant, so changing one gives this family
    # its own merchant and answers with that.
    def save_changes(attributes)
      if @merchant.is_a?(FamilyMerchant)
        @merchant.update!(attributes)
        return @merchant
      end
      return @merchant unless @merchant.needs_family_copy?(attributes)

      @merchant.convert_to_family_merchant_for(family, attributes)
    end

    def merchant_json(merchant)
      super.merge(
        has_uploaded_logo: merchant.logo.attached?,
        color: merchant.color,
        website_url: merchant.website_url,
        source: merchant.source
      )
    end

    def render_name_taken
      render_unprocessable("Name has already been taken")
    end

    def render_record_error(error)
      render_unprocessable(*(error.record&.errors&.full_messages.presence || [ error.message ]))
    end

    def render_unprocessable(*messages, code: "unprocessable_entity")
      render_json({
        error: code,
        message: messages.join(", "),
        errors: messages
      }, status: :unprocessable_entity)
    end
end
