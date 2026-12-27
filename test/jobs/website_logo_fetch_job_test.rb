require "test_helper"

class WebsiteLogoFetchJobTest < ActiveJob::TestCase
  test "stores what it finds, and does not ask again before it is due" do
    WebsiteLogo::Fetcher.any_instance.expects(:webp).once.returns("webp")

    2.times { WebsiteLogoFetchJob.perform_now("shop.example") }

    assert_equal "webp", WebsiteLogo.find_by!(domain: "shop.example").data
  end

  test "does nothing once the setting is off" do
    Setting.stubs(:merchant_logo_fetch_enabled).returns(false)
    WebsiteLogo::Fetcher.any_instance.expects(:webp).never

    assert_no_difference(-> { WebsiteLogo.count }) { WebsiteLogoFetchJob.perform_now("shop.example") }
  end

  test "keeps its own pace, so that account logos never wait for merchants" do
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)

    travel_to Time.zone.at(1_800_000_000) do
      3.times { |index| WebsiteLogoFetchJob.perform_paced("shop#{index}.example") }
      assert_equal [ 0, 30, 60 ], enqueued_waits

      clear_enqueued_jobs
      2.times { AccountLogoFetchJob.perform_paced(accounts(:depository)) }
      assert_equal [ 0, 20 ], enqueued_waits

      clear_enqueued_jobs
      WebsiteLogoFetchJob.perform_paced("late.example")
      assert_equal [ 90 ], enqueued_waits
    end
  end

  private
    def enqueued_waits
      enqueued_jobs.map { |job| ((job[:at] || Time.current.to_f) - Time.current.to_f).round }
    end
end
