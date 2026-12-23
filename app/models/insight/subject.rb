# The records and dates an insight is about, for clients that link to them as
# the web's cards do (InsightsHelper#insight_action). The account needs no check
# of its own: Insight.visible hides an insight whose account not everyone sees.
class Insight::Subject
  def initialize(insight)
    @insight = insight
  end

  def as_json(*)
    {
      account_id: metadata["account_id"],
      categories: categories.map { |id, name| { id: id, name: name } },
      start_date: insight.period_start&.iso8601,
      end_date: insight.period_end&.iso8601
    }
  end

  private
    attr_reader :insight

    def metadata
      insight.metadata || {}
    end

    def categories
      case insight.insight_type
      when "spending_anomaly"
        insight.family.categories.where(id: metadata["category_id"]).pluck(:id, :name)
      when "bank_fees"
        insight.family.categories.fees.order(:name).pluck(:id, :name)
      else
        []
      end
    end
end
