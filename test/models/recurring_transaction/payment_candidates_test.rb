require "test_helper"

class RecurringTransaction::PaymentCandidatesTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @series = recurring_transactions(:netflix_subscription)
    @occurrence = @series.recurring_occurrences.create!(
      family: @user.family, original_due_on: Date.current, due_on: Date.current, currency: "USD"
    )
    @match = charge("Netflix", 15.99, merchant: @series.merchant)
    @unrelated = charge("Groceries", 16.50)
  end

  test "ranks what the matcher recognizes and leaves the rest to the other list" do
    ranked = candidates.ranked.map(&:first)

    assert_equal [ @match ], ranked
    assert_includes candidates.others, @match
    assert_includes candidates.others(except: ranked), @unrelated
    assert_not_includes candidates.others(except: ranked), @match
  end

  test "a search looks past the dates around the bill" do
    old = charge("Groceries last year", 16.50, date: Date.current - 300)

    assert_not_includes candidates.others, old
    assert_equal [ old ], candidates.others(query: "last year")
  end

  test "an accountless bill offers only transactions of accounts the user can see" do
    @series.update!(account: nil)
    accounts(:depository).update!(owner: @user)
    stranger = User.create!(family: @user.family, email: "stranger@example.com", password: "password123",
                            password_confirmation: "password123", role: "member")

    assert_includes candidates.others, @unrelated
    assert_not_includes candidates(user: stranger).others, @unrelated
  end

  private

    def candidates(user: @user)
      RecurringTransaction::PaymentCandidates.new(@occurrence, user: user)
    end

    def charge(name, amount, date: Date.current, merchant: nil)
      accounts(:depository).entries.create!(
        date: date, amount: amount, currency: "USD", name: name, entryable: Transaction.new(merchant: merchant)
      )
    end
end
