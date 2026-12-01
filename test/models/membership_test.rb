require "test_helper"

class MembershipTest < ActiveSupport::TestCase
  test "role must be admin or member" do
    m = Membership.new(user: users(:one), hub: hubs(:catalunya), role: "bogus")
    assert_not m.valid?
  end

  test "a user can belong to a hub only once" do
    # fixtures already make user :one a member of :wallonie
    dup = Membership.new(user: users(:one), hub: hubs(:wallonie), role: "member")
    assert_not dup.valid?
  end
end
