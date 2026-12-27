class Rule::ConditionFilter::TransactionMerchant < Rule::ConditionFilter
  def type
    "select"
  end

  def options
    family.available_merchants_for(Current.user).alphabetically.pluck(:name, :id)
  end

  def prepare(scope)
    scope.left_joins(:merchant)
  end

  # A payment still counts as one of the merchant it was reported under after a name
  # of the family led it to another one, or matching would switch rules off.
  def apply(scope, operator, value)
    case operator
    when "=" then scope.where(Transaction.reported_under_sql(value))
    when "!=" then scope.where.not(Transaction.reported_under_sql(value))
    else scope.where(build_sanitized_where_condition("merchants.id", operator, value))
    end
  end
end
