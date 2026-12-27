class MerchantAliasesController < ApplicationController
  before_action :require_non_guest!
  before_action :set_merchant_alias, only: %i[edit update destroy]

  def new
    @merchant_alias = Current.family.merchant_aliases.new(match_kind: "contains")
  end

  def create
    @merchant_alias = Current.family.merchant_aliases.new
    save_rule(form: :new)
  end

  def edit
  end

  def update
    save_rule(form: :edit)
  end

  def destroy
    if params[:undo] == "1"
      changed = @merchant_alias.undo_and_destroy!(Current.user)
      notice = t(".success_undone", count: changed)
    else
      @merchant_alias.destroy!
      notice = t(".success")
    end

    frame_redirect_to family_merchants_path, notice: notice
  end

  private
    def set_merchant_alias
      @merchant_alias = Current.family.merchant_aliases.visible_to(Current.user).find(params[:id])
    end

    # Goes on to the transactions that are already there, if the rule applies to any
    def save_rule(form:)
      @merchant_alias.assign_attributes(rule_attributes)
      return render(form, status: :unprocessable_entity) unless @merchant_alias.save_if_free

      has_existing = @merchant_alias.existing_transactions(Current.user).matching.exists?
      path = has_existing ? merchant_alias_existing_transactions_path(@merchant_alias) : family_merchants_path
      frame_redirect_to path, notice: t("merchant_aliases.saved")
    end

    def rule_attributes
      submitted = params.expect(merchant_alias: %i[match_kind name merchant_id])
      {
        match_kind: submitted[:match_kind], name: submitted[:name], origin: "user",
        merchant: @merchant_alias.selectable_merchants(Current.user).find_by(id: submitted[:merchant_id])
      }
    end
end
