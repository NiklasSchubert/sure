# frozen_string_literal: true

# The names that stand for one of the family's merchants: remembered from merges,
# and the rules of the web's merchants page.
class Api::V1::MerchantAliasesController < Api::V1::BaseController
  wrap_parameters false

  before_action :ensure_read_scope, only: :index
  before_action :ensure_write_scope, except: :index
  before_action :reject_guest_writes!, except: :index
  before_action :set_merchant_alias, only: %i[update destroy]

  # GET /api/v1/merchant_aliases
  def index
    @merchant_aliases = family.merchant_aliases.visible_to(current_resource_owner).in_list_order
                              .includes(merchant: [ :website_logo, { logo_attachment: :blob } ])
    @can_change = !current_resource_owner.guest?
    @auto_merge = family.auto_merge_merchants?
    render :index
  end

  # POST /api/v1/merchant_aliases
  def create
    @merchant_alias = family.merchant_aliases.new
    save_rule(status: :created)
  end

  # PATCH /api/v1/merchant_aliases/:id
  def update
    save_rule(status: :ok)
  end

  # DELETE /api/v1/merchant_aliases/:id
  def destroy
    if ActiveModel::Type::Boolean.new.cast(params[:undo])
      @merchant_alias.undo_and_destroy!(current_resource_owner)
    else
      @merchant_alias.destroy!
    end
    head :no_content
  end

  private

    def family
      current_resource_owner.family
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_merchant_alias
      raise ActiveRecord::RecordNotFound unless valid_uuid?(params[:id])

      @merchant_alias = family.merchant_aliases.visible_to(current_resource_owner).find(params[:id])
    rescue ActiveRecord::RecordNotFound
      render_json({ error: "not_found", message: "Merchant rule not found" }, status: :not_found)
    end

    def save_rule(status:)
      @merchant_alias.assign_by_user(rule_attributes)
      return render(:show, status: status) if @merchant_alias.save_if_free

      messages = @merchant_alias.errors.full_messages
      render_json({ error: "unprocessable_entity", message: messages.join(", "), errors: messages }, status: :unprocessable_entity)
    end

    def rule_attributes
      submitted = params.expect(merchant_alias: %i[match_kind name merchant_id])
      attributes = submitted.slice(:match_kind, :name).to_h
      return attributes unless submitted.key?(:merchant_id)

      merchant_id = submitted[:merchant_id]
      merchant = @merchant_alias.selectable_merchants(current_resource_owner).find_by(id: merchant_id) if valid_uuid?(merchant_id)
      attributes.merge(merchant: merchant)
    end
end
