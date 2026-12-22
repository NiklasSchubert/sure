require "test_helper"

class EnableBankingItem::PsuPresenceTest < ActiveSupport::TestCase
  setup do
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)

    @family = families(:dylan_family)
    @item = EnableBankingItem.new(family: @family, aspsp_required_psu_headers: [ "PSU-IP-Address" ], last_psu_ip: "81.2.3.4")
    @presence = EnableBankingItem::PsuPresence.new(ip: "81.2.3.99", user_agent: "ExampleClient/1.0")
  end

  test "a present user's headers replace the stored address until the presence expires" do
    assert_equal({ "Psu-Ip-Address" => "81.2.3.4" }, @item.build_psu_headers)

    @presence.remember_for(@family)
    assert_equal({ "Psu-Ip-Address" => "81.2.3.99", "Psu-User-Agent" => "ExampleClient/1.0" }, @item.build_psu_headers)

    travel EnableBankingItem::PsuPresence::TTL + 1.second
    assert_equal({ "Psu-Ip-Address" => "81.2.3.4" }, @item.build_psu_headers)
  end

  test "a present user's headers are sent to a bank that requires none" do
    @item.aspsp_required_psu_headers = []
    assert_equal({}, @item.build_psu_headers)

    @presence.remember_for(@family)
    assert_equal @presence.headers, @item.build_psu_headers
  end

  test "no headers are sent when the presence covers only some of the required ones" do
    @presence.remember_for(@family)
    @item.aspsp_required_psu_headers = [ "Psu-Ip-Address", "Psu-Geo-Location" ]

    assert_equal({}, @item.build_psu_headers)
  end

  test "another family's presence is not used" do
    @presence.remember_for(families(:empty))

    assert_equal({ "Psu-Ip-Address" => "81.2.3.4" }, @item.build_psu_headers)
  end

  test "a presence without a user agent does not satisfy a bank that requires one" do
    without_user_agent = EnableBankingItem::PsuPresence.new(ip: "81.2.3.99", user_agent: "")
    @item.aspsp_required_psu_headers = [ "Psu-Ip-Address", "Psu-User-Agent" ]

    assert @presence.satisfies?(@item)
    assert_not without_user_agent.satisfies?(@item)
  end
end
