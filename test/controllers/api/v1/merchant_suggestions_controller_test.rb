# frozen_string_literal: true

require "test_helper"

class Api::V1::MerchantSuggestionsControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper, EntriesTestHelper, LogoTestHelper, MerchantAliasTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @user.api_keys.active.destroy_all
    @headers = headers_for(@user)
    @read_only_headers = headers_for(@user, scopes: [ "read" ], source: "mobile")

    @rewe = @family.merchants.create!(name: "Rewe")
    @branch = bank_merchant("REWE Berlin Mitte")
    @transaction = import_from_bank("1", merchant: @branch)
    @answer = { merchant_id: @branch.id, suggested_id: @rewe.id }
  end

  test "lists what to ask" do
    get api_v1_merchant_suggestions_url, headers: @read_only_headers

    assert_response :success
    body = response.parsed_body
    assert_equal [ true, 1 ], body.values_at("can_change", "total_count")
    suggestion = body.fetch("merchant_suggestions").sole
    assert_equal %w[brand merchant target transactions_count], suggestion.keys.sort
    assert_equal [ "Rewe", 1, @branch.id, @rewe.id ],
                 [ suggestion["brand"], suggestion["transactions_count"], suggestion.dig("merchant", "id"), suggestion.dig("target", "id") ]
    assert_equal %w[color id logo_url name source type website_url], suggestion["merchant"].keys.sort
  end

  test "stored logos show and are loaded at once" do
    create_website_logo("rewe.de")
    @rewe.update!(website_url: "rewe.de")
    import_from_bank("2", merchant: bank_merchant("REWE Hamburg Altona"))
    suggestions = nil

    assert_queries_match(/FROM "website_logos"/, count: 1) do
      assert_queries_match(/FROM "active_storage_attachments"/, count: 1) { suggestions = open_suggestions }
    end

    logo_urls = suggestions.map { |suggestion| suggestion.dig("target", "logo_url") }
    assert_equal [ logo_api_v1_merchant_url(@rewe, v: "v1") ] * 2, logo_urls
  end

  test "merge answers with the merchant that stays" do
    answer(:merge)

    assert_response :success
    assert_equal @rewe.id, response.parsed_body["id"]
    assert_equal @rewe, @transaction.reload.merchant
    assert_empty open_suggestions
  end

  test "merge into another merchant also declines the suggested one" do
    bakery = @family.merchants.create!(name: "Bakery")
    answer(:merge, { target_id: bakery.id })

    assert_response :success
    assert_equal bakery, @transaction.reload.merchant
    assert_equal 1, @family.rejected_merchant_merges.count
  end

  test "reject is remembered" do
    answer(:reject)

    assert_response :no_content
    assert_equal @branch, @transaction.reload.merchant
    assert_empty open_suggestions
  end

  test "merchants of others and those that are gone are not found" do
    theirs = families(:empty).merchants.create!(name: "Rewe")
    [ { suggested_id: theirs.id }, { merchant_id: "gone" }, { target_id: theirs.id }, { target_id: @branch.id }, { target_id: nil } ].each do |change|
      answer(:merge, change)
      assert_response :not_found
      assert_equal "not_found", response.parsed_body["error"]
    end
    assert_equal @branch, @transaction.reload.merchant
  end

  test "two bills that cannot be merged are reported" do
    Merchant::Merger.any_instance.stubs(:merge!).raises(
      Merchant::Merger::RecurringSeriesConflictError.new(*2.times.map { recurring_transactions(:netflix_subscription) })
    )
    answer(:merge)

    assert_response :unprocessable_entity
    assert_equal "recurring_series_conflict", response.parsed_body["error"]
  end

  test "the automatic part can be switched, and on starts it" do
    patch api_v1_merchant_matching_url, params: { auto_merge: false }, headers: @headers, as: :json
    assert_equal({ "auto_merge" => false }, response.parsed_body)
    assert_not @family.reload.auto_merge_merchants?

    assert_enqueued_with(job: MatchMerchantBrandsJob, args: [ @family ]) do
      patch api_v1_merchant_matching_url, params: { auto_merge: true }, headers: @headers, as: :json
    end
    assert @family.reload.auto_merge_merchants?

    patch api_v1_merchant_matching_url, params: { auto_merge: "maybe" }, headers: @headers, as: :json
    assert_response :unprocessable_entity
  end

  test "changes need the write scope and somebody who may edit merchants" do
    { @read_only_headers => :forbidden, headers_for(family_guest) => :forbidden, {} => :unauthorized }.each do |headers, status|
      answer(:merge, headers: headers)
      assert_response status
      answer(:reject, headers: headers)
      assert_response status
      patch api_v1_merchant_matching_url, params: { auto_merge: false }, headers: headers, as: :json
      assert_response status
    end
    assert_equal [ @branch, true, 0 ], [ @transaction.reload.merchant, @family.reload.auto_merge_merchants?, @family.rejected_merchant_merges.count ]

    member = users(:family_member)
    member.api_keys.active.destroy_all
    answer(:reject, headers: headers_for(member))
    assert_response :no_content
  end

  test "guests are asked nothing" do
    get api_v1_merchant_suggestions_url, headers: headers_for(family_guest, scopes: [ "read" ])

    assert_response :success
    assert_equal [ false, 0, [] ], response.parsed_body.values_at("can_change", "total_count", "merchant_suggestions")
  end

  test "a transaction hints at the question about its merchant" do
    get api_v1_transaction_merchant_match_url(@transaction), headers: @read_only_headers
    assert_equal @rewe.id, response.parsed_body.dig("merchant_suggestion", "target", "id")

    answer(:reject)
    get api_v1_transaction_merchant_match_url(@transaction), headers: @read_only_headers
    assert_nil response.parsed_body.fetch("merchant_suggestion")
  end

  private
    def answer(action, change = {}, headers: @headers)
      post "/api/v1/merchant_suggestions/#{action}", params: @answer.merge(change), headers: headers, as: :json
    end

    def open_suggestions
      get api_v1_merchant_suggestions_url, headers: @headers
      response.parsed_body.fetch("merchant_suggestions")
    end
end
