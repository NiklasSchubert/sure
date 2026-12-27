# frozen_string_literal: true

require "test_helper"

class Api::V1::FamilyMembersControllerTest < ActionDispatch::IntegrationTest
  include MobileAppTestHelper

  setup do
    @admin = users(:family_admin)
    @member = users(:family_member)
  end

  test "lists the members, removable ones for an admin only" do
    { @admin => [ false, true ], @member => [ false, false ] }.each do |user, removable|
      get api_v1_family_members_url, headers: sign_in_app(user, scopes: "read")

      assert_response :success
      assert_equal [
        { "id" => @admin.id, "name" => "Bob Dylan", "role" => "admin", "removable" => removable.first },
        { "id" => @member.id, "name" => "Jakob Dylan", "role" => "member", "removable" => removable.last }
      ].sort_by { |member| member["id"] }, response.parsed_body["family_members"].sort_by { |member| member["id"] }
    end
  end

  test "guests see no members, like on the web" do
    get api_v1_family_members_url, headers: sign_in_app(users(:intro_user))

    assert_api_error :forbidden, "forbidden"
  end

  test "an admin removes a member with the invitation" do
    invitations(:one).update_columns(email: @member.email, accepted_at: Time.current)

    assert_difference [ "User.count", "Invitation.count" ], -1 do
      remove @member, headers: sign_in_app(@admin)
    end

    assert_response :no_content
    assert_not User.exists?(@member.id)
  end

  test "admins cannot remove themselves" do
    assert_kept(@admin, by: @admin) { assert_api_error :unprocessable_entity, "cannot_remove_self" }
  end

  test "members cannot remove anyone" do
    assert_kept(@admin, by: @member) { assert_api_error :forbidden, "forbidden" }
  end

  test "a member with accounts in another family stays" do
    accounts(:depository).update_columns(family_id: families(:empty).id, owner_id: @member.id)

    assert_kept(@member, by: @admin) { assert_api_error :unprocessable_entity, "member_owns_other_family_data" }
  end

  test "the last super admin stays" do
    @member.update_columns(role: "super_admin")
    User.where(role: "super_admin").where.not(id: @member.id).update_all(role: "admin")

    assert_kept(@member, by: @admin) { assert_api_error :unprocessable_entity, "member_removal_failed" }
  end

  test "people of other households are not found" do
    assert_kept(users(:josh), by: @admin) { assert_response :not_found }

    delete api_v1_family_member_url("nobody"), headers: sign_in_app(@admin)
    assert_response :not_found
  end

  test "only the mobile app removes members" do
    assert_no_difference "User.count" do
      assert_only_for_mobile_app(@admin) { |headers| remove @member, headers: headers }
    end
  end

  test "only the mobile app lists members" do
    assert_only_for_mobile_app(@admin, writes: false) { |headers| get api_v1_family_members_url, headers: headers }
  end

  private

    def remove(member, headers:)
      delete api_v1_family_member_url(member), headers: headers
    end

    def assert_kept(member, by:)
      remove member, headers: sign_in_app(by)
      yield
      assert User.exists?(member.id)
    end
end
