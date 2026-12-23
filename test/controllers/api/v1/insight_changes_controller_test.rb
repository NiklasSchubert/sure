# frozen_string_literal: true

require "test_helper"

class Api::V1::InsightChangesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = users(:family_admin)
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => true))
    @api_key = create_api_key("read_write", source: "mobile")
    @insight = @user.family.insights.create!(
      insight_type: "idle_cash",
      priority: "medium",
      status: "active",
      title: "Put idle cash to work",
      body: "One account has more cash than usual.",
      generated_at: Time.current,
      dedup_key: "insight-changes-test"
    )
  end

  test "undoes an acknowledgement and returns the insight to the feed as read" do
    patch acknowledge_api_v1_insight_url(@insight), headers: api_headers(@api_key)
    read_at = @insight.reload.read_at
    assert_not_includes listed_ids, @insight.id

    patch unacknowledge_api_v1_insight_url(@insight), headers: api_headers(@api_key)

    assert_response :no_content
    assert @insight.reload.read?
    assert_nil @insight.dismissed_at
    assert_equal read_at, @insight.read_at
    assert_includes listed_ids, @insight.id
  end

  test "an undo leaves an insight alone that is not acknowledged" do
    %w[active read expired].each do |status|
      @insight.update!(status: status)

      patch unacknowledge_api_v1_insight_url(@insight), headers: api_headers(@api_key)

      assert_response :no_content
      assert_equal status, @insight.reload.status
    end
  end

  test "cannot undo for another family's, a hidden account's or an unknown insight" do
    @insight.acknowledge!
    @insight.update!(family: families(:empty))
    assert_undo_not_found(@insight.id)

    @insight.update!(family: @user.family, metadata: { account_id: accounts(:connected).id })
    assert_undo_not_found(@insight.id)
    assert @insight.reload.acknowledged?

    assert_undo_not_found(SecureRandom.uuid)
    assert_undo_not_found("invalid")
  end

  test "rechecks account visibility after acquiring the insight lock" do
    account = accounts(:depository)
    account.family.users.where(active: true).where.not(id: account.owner_id).find_each do |member|
      account.account_shares.find_or_create_by!(user: member) { |share| share.permission = "read_only" }
    end
    @insight.acknowledge!
    @insight.update!(metadata: { account_id: account.id })
    assert @user.family.insights.about_shared_accounts.exists?(@insight.id)

    Insight.any_instance.expects(:lock!).with do |lock|
      account.update!(status: :disabled)
      lock == true
    end

    assert_undo_not_found(@insight.id)
    assert @insight.reload.acknowledged?
  end

  test "refresh queues generation for the caller's family" do
    assert_enqueued_with(job: GenerateInsightsJob, args: [ { family_id: @user.family_id } ]) do
      post refresh_api_v1_insights_url, headers: api_headers(@api_key)
    end

    assert_response :accepted
    assert_equal I18n.t("insights.refresh.queued"), response.parsed_body.fetch("message")
  end

  test "listing insights does not queue generation" do
    assert_no_enqueued_jobs(only: GenerateInsightsJob) { listed_ids }
  end

  test "rejects a read-only key" do
    read_key = create_api_key("read", source: "web")

    assert_changes_rejected(read_key, status: :forbidden, error: "insufficient_scope")
  end

  test "rejects guests" do
    @user.update!(role: :guest)

    assert_changes_rejected(@api_key, status: :forbidden, error: "forbidden")
  end

  test "rejects users without preview features" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    assert_changes_rejected(@api_key, status: :forbidden, error: "feature_disabled")
  end

  test "rejects requests without a key" do
    @insight.acknowledge!

    patch unacknowledge_api_v1_insight_url(@insight)
    assert_response :unauthorized

    assert_no_enqueued_jobs(only: GenerateInsightsJob) { post refresh_api_v1_insights_url }
    assert_response :unauthorized
    assert @insight.reload.acknowledged?
  end

  test "the feed names what an insight is about" do
    category = categories(:food_and_drink)
    @insight.update!(insight_type: "spending_anomaly", metadata: { category_id: category.id })

    get api_v1_insights_url, headers: api_headers(@api_key)

    listed = response.parsed_body.fetch("insights").find { |insight| insight.fetch("id") == @insight.id }
    assert_equal [ { "id" => category.id, "name" => category.name } ], listed.dig("subject", "categories")
  end

  private
    def create_api_key(scope, source:)
      ApiKey.create!(user: @user, name: "Insights #{scope}", key: ApiKey.generate_secure_key, scopes: [ scope ], source: source)
    end

    def listed_ids
      get api_v1_insights_url, headers: api_headers(@api_key)
      assert_response :success
      response.parsed_body.fetch("insights").pluck("id")
    end

    def assert_undo_not_found(id)
      patch unacknowledge_api_v1_insight_url(id), headers: api_headers(@api_key)
      assert_response :not_found
      assert_equal "record_not_found", response.parsed_body.fetch("error")
    end

    def assert_changes_rejected(api_key, status:, error:)
      @insight.acknowledge!

      patch unacknowledge_api_v1_insight_url(@insight), headers: api_headers(api_key)
      assert_response status
      assert_equal error, response.parsed_body.fetch("error")
      assert @insight.reload.acknowledged?

      assert_no_enqueued_jobs(only: GenerateInsightsJob) do
        post refresh_api_v1_insights_url, headers: api_headers(api_key)
      end
      assert_response status
      assert_equal error, response.parsed_body.fetch("error")
    end
end
