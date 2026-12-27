require "test_helper"

class WebsiteLogoBackfillJobTest < ActiveJob::TestCase
  setup do
    Merchant.update_all(website_url: nil, website_domain: nil)
    @merchant = merchants(:netflix)
    @merchant.update_columns(website_url: "https://www.shop.example")
  end

  test "looks for the logos of merchants from before, once per website" do
    merchants(:amazon).update_columns(website_url: "shop.example")

    WebsiteLogoBackfillJob.perform_now

    assert_equal "shop.example", @merchant.reload.website_domain
    assert_equal [ [ "shop.example" ] ], fetched
  end

  test "asks again for aged logos only, within the limit" do
    merchants(:amazon).update_columns(website_domain: "aged.example")
    WebsiteLogo.create!(domain: "aged.example", version: "v", checked_at: 31.days.ago)
    @merchant.update_columns(website_domain: "fresh.example")
    WebsiteLogo.create!(domain: "fresh.example", version: "v", checked_at: 1.day.ago)

    WebsiteLogoBackfillJob.perform_now(batch_size: 0)
    assert_empty fetched

    WebsiteLogoBackfillJob.perform_now(batch_size: 1)
    assert_equal [ [ "aged.example" ] ], fetched
  end

  test "deletes the logos of websites no merchant has" do
    WebsiteLogo.create!(domain: "gone.example", version: "v", checked_at: Time.current)
    kept = WebsiteLogo.create!(domain: "shop.example", version: "v", checked_at: Time.current)

    WebsiteLogoBackfillJob.perform_now

    assert_equal [ kept ], WebsiteLogo.all.to_a
  end

  test "asks nobody while the setting is off" do
    Setting.stubs(:merchant_logo_fetch_enabled).returns(false)

    WebsiteLogoBackfillJob.perform_now

    assert_empty fetched
  end

  private
    def fetched
      enqueued_jobs.select { |job| job["job_class"] == "WebsiteLogoFetchJob" }.map { |job| job["arguments"] }
    end
end
