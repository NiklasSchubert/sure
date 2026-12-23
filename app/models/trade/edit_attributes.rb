# Turns what a person enters when editing a trade into the attributes its entry
# is updated with: signed quantity and amount, label and name.
class Trade::EditAttributes
  INCOME_LABELS = %w[Dividend Interest].freeze

  def initialize(entry, submitted)
    @entry = entry
    @submitted = submitted
  end

  # @return [ActionController::Parameters, ActiveSupport::HashWithIndifferentAccess] the class it was given
  def to_update
    update_params = submitted

    # Income trades (Dividend/Interest) store amounts as negative (inflow convention).
    # The form displays the absolute value, so we re-negate before saving.
    if INCOME_LABELS.include?(entry.trade&.investment_activity_label) && update_params[:amount].present?
      update_params = update_params.merge(amount: -update_params[:amount].to_d.abs)
    end

    return update_params unless update_params[:entryable_attributes].present?

    update_params = update_params.merge(entryable_type: "Trade")

    qty = update_params[:entryable_attributes][:qty]
    price = update_params[:entryable_attributes][:price]
    fee = update_params[:entryable_attributes][:fee]
    nature = update_params[:nature]

    if qty.present? && price.present?
      is_sell = nature == "inflow"
      qty = is_sell ? -qty.to_d.abs : qty.to_d.abs
      fee_val = fee.present? ? fee.to_d : (entry.trade&.fee || 0)
      update_params[:entryable_attributes][:qty] = qty
      update_params[:amount] = qty * price.to_d + fee_val

      # Sync investment_activity_label with Buy/Sell type if not explicitly set to something else
      # Check both the submitted param and the existing record's label
      current_label = update_params[:entryable_attributes][:investment_activity_label].presence ||
                      entry.trade&.investment_activity_label
      if current_label.blank? || current_label == "Buy" || current_label == "Sell"
        update_params[:entryable_attributes][:investment_activity_label] = is_sell ? "Sell" : "Buy"
      end

      # Update entry name to reflect Buy/Sell change
      ticker = entry.trade&.security&.ticker
      if ticker.present?
        update_params[:name] = Trade.build_name(is_sell ? "sell" : "buy", qty.abs, ticker)
      end
    end

    update_params.except(:nature)
  end

  private
    attr_reader :entry, :submitted
end
