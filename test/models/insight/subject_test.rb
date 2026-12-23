require "test_helper"

class Insight::SubjectTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
  end

  test "names the category of a spending anomaly" do
    category = categories(:food_and_drink)

    subject = subject_of("spending_anomaly", metadata: { category_id: category.id })

    assert_equal [ { id: category.id, name: category.name } ], subject[:categories]
    assert_nil subject[:account_id]
  end

  test "leaves out a category that was deleted or belongs to another family" do
    foreign = families(:empty).categories.create!(name: "Foreign", color: "#000000", lucide_icon: "shapes")

    [ SecureRandom.uuid, foreign.id, nil ].each do |category_id|
      assert_empty subject_of("spending_anomaly", metadata: { category_id: category_id })[:categories]
    end
  end

  test "names the account, the fee categories and the dates of bank fees" do
    fees = @family.categories.fees.first ||
      @family.categories.create!(name: I18n.t(Category::FEES_NAME_KEY), color: "#000000", lucide_icon: "receipt")
    account = accounts(:depository)

    subject = subject_of(
      "bank_fees",
      metadata: { account_id: account.id },
      period_start: Date.new(2026, 5, 1),
      period_end: Date.new(2026, 5, 31)
    )

    assert_equal account.id, subject[:account_id]
    assert_includes subject[:categories], { id: fees.id, name: fees.name }
    assert_equal [ "2026-05-01", "2026-05-31" ], subject.values_at(:start_date, :end_date)
  end

  test "is empty for an insight that names nothing" do
    assert_equal({ account_id: nil, categories: [], start_date: nil, end_date: nil }, subject_of("net_worth_milestone"))
  end

  private
    def subject_of(type, **attributes)
      Insight::Subject.new(@family.insights.build(insight_type: type, **attributes)).as_json
    end
end
