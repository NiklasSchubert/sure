# frozen_string_literal: true

require "test_helper"

class Api::V1::FamilyInvitationsControllerTest < ActionDispatch::IntegrationTest
  include MobileAppTestHelper, ActionMailer::TestHelper

  setup do
    @admin = users(:family_admin)
    @member = users(:family_member)
    @headers = sign_in_app(@admin)
  end

  test "lists pending invitations, with the link on a self-hosted server only" do
    invitations(:two).update_columns(expires_at: 1.minute.ago)

    get api_v1_family_invitations_url, headers: @headers
    assert_response :success
    assert_equal [ invitations(:one).id ], response.parsed_body["family_invitations"].pluck("id")
    assert_equal [ "test@example.com", "member", nil ], listed.values_at("email", "role", "url")
    assert_not_includes response.body, "valid-token-123"

    self_host
    get api_v1_family_invitations_url, headers: @headers
    assert_equal accept_invitation_url("valid-token-123"), listed["url"]
  end

  test "members see invitations and links too, but have no role to offer" do
    self_host
    get api_v1_family_invitations_url, headers: sign_in_app(@member)

    assert_response :success
    assert_equal accept_invitation_url("valid-token-123"), response.parsed_body["family_invitations"].find { |invitation| invitation["email"] == "test@example.com" }["url"]
    assert_equal [], response.parsed_body["offered_roles"]
  end

  test "offers the roles of the web's form" do
    { false => %w[admin member], true => %w[admin member guest] }.each do |has_intro, roles|
      FeatureFlags.stubs(:intro_ui?).returns(has_intro)
      get api_v1_family_invitations_url, headers: @headers
      assert_equal roles, response.parsed_body["offered_roles"]
    end
  end

  test "invites one person in every role" do
    Invitation::ROLES.each do |role|
      assert_enqueued_emails(1) { invite "#{role}@example.com", role }

      assert_response :success
      assert_equal [ { "email" => "#{role}@example.com", "status" => "sent", "detail" => nil } ], response.parsed_body["results"]
      invitation = Invitation.find_by!(email: "#{role}@example.com")
      assert_equal [ role, @admin, @admin.family ], [ invitation.role, invitation.inviter, invitation.family ]
    end
  end

  test "reports on each of several people, and sends no mail when self-hosted" do
    self_host

    assert_difference "Invitation.count", 2 do
      assert_no_enqueued_emails { invite "a@example.com, B@example.com\ntest@example.com nobody", "guest" }
    end

    assert_response :success
    assert_equal %w[link_only link_only invalid invalid], response.parsed_body["results"].pluck("status")
    assert_equal "Email has already been invited to this family", response.parsed_body["results"][2]["detail"]
  end

  test "refuses admins in bulk, too many, nobody and unknown roles" do
    too_many = Array.new(BulkInvitation::MAX_BULK_INVITES + 1) { |index| "person#{index}@example.com" }.join(",")

    [ [ "a@example.com b@example.com", "admin" ], [ too_many, "member" ], [ " , ", "member" ], [ nil, "member" ],
      [ "a@example.com", "super_admin" ], [ "a@example.com", nil ], [ [ "a@example.com" ], "member" ] ].each do |emails, role|
      assert_no_difference("Invitation.count") { invite emails, role }
      assert_api_error :unprocessable_entity, "validation_failed"
    end
  end

  test "cancels an invitation" do
    assert_difference("Invitation.count", -1) { cancel invitations(:one) }

    assert_response :no_content
  end

  test "invitations of other households are not found" do
    [ invitations(:other_family), "nobody" ].each do |invitation|
      assert_no_difference("Invitation.count") { cancel invitation }
      assert_response :not_found
    end
  end

  test "members cannot invite or cancel, and guests see nothing" do
    @headers = sign_in_app(@member)
    assert_no_difference "Invitation.count" do
      invite "a@example.com", "member"
      assert_api_error :forbidden, "forbidden"
      cancel invitations(:one)
      assert_api_error :forbidden, "forbidden"
    end

    get api_v1_family_invitations_url, headers: sign_in_app(users(:intro_user))
    assert_api_error :forbidden, "forbidden"
  end

  test "only the mobile app reads and changes invitations" do
    assert_no_difference "Invitation.count" do
      assert_only_for_mobile_app(@admin, writes: false) { |headers| get api_v1_family_invitations_url, headers: headers }
      [ -> { invite "a@example.com", "member" }, -> { cancel invitations(:one) } ].each do |request|
        assert_only_for_mobile_app(@admin) do |headers|
          @headers = headers
          request.call
        end
      end
    end
  end

  private

    def self_host
      Rails.configuration.stubs(:app_mode).returns("self_hosted".inquiry)
    end

    def listed
      response.parsed_body["family_invitations"].first
    end

    def invite(emails, role)
      post api_v1_family_invitations_url, params: { emails: emails, role: role }, headers: @headers, as: :json
    end

    def cancel(invitation)
      delete api_v1_family_invitation_url(invitation), headers: @headers
    end
end
