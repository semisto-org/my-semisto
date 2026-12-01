require "test_helper"

class InterfaceGrantTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub  = hubs(:wallonie)
  end

  test "a hub-scoped interface requires a hub" do
    grant = InterfaceGrant.new(user: @user, interface: "administratio", hub: nil)
    assert_not grant.valid?
    assert_includes grant.errors.attribute_names, :hub_id
  end

  test "a hub-scoped interface is valid with a hub" do
    grant = InterfaceGrant.new(user: @user, interface: "administratio", hub: @hub)
    assert grant.valid?, grant.errors.full_messages.to_sentence
  end

  test "planto (global) must not carry a hub" do
    grant = InterfaceGrant.new(user: @user, interface: "planto", hub: @hub)
    assert_not grant.valid?
    assert_includes grant.errors.attribute_names, :hub_id
  end

  test "planto is valid without a hub" do
    grant = InterfaceGrant.new(user: @user, interface: "planto", hub: nil)
    assert grant.valid?, grant.errors.full_messages.to_sentence
  end

  test "unknown interface is rejected" do
    assert_not InterfaceGrant.new(user: @user, interface: "projecto", hub: @hub).valid?
  end

  test "uniqueness per (user, interface, hub)" do
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    dup = InterfaceGrant.new(user: @user, interface: "administratio", hub: @hub)
    assert_not dup.valid?
  end

  test "the same interface can be granted in two different hubs" do
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    other = InterfaceGrant.new(user: @user, interface: "administratio", hub: hubs(:catalunya))
    assert other.valid?, other.errors.full_messages.to_sentence
  end

  test "DB CHECK constraint backstops a planto grant with a hub (bypassing validations)" do
    assert_raises(ActiveRecord::StatementInvalid) do
      InterfaceGrant.connection.execute(
        "INSERT INTO interface_grants (user_id, interface, hub_id, created_at, updated_at) " \
        "VALUES (#{@user.id}, 'planto', #{@hub.id}, now(), now())"
      )
    end
  end

  test "User#granted? is false without a grant (and Projecto is never granted)" do
    Current.hub = @hub
    assert_not @user.granted?(:administratio)
    assert_not @user.granted?(:projecto) # Projecto = Membership, jamais un grant (ISC-203)
  end

  test "User#granted? fails closed for an unknown interface" do
    Current.hub = @hub
    assert_not @user.granted?(:bogus)
  end

  test "User#granted? true for a hub interface in the matching hub only" do
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    assert @user.granted?(:administratio, hub: @hub)
    assert_not @user.granted?(:administratio, hub: hubs(:catalunya))
  end

  test "User#granted? for planto ignores the hub" do
    InterfaceGrant.create!(user: @user, interface: "planto", hub: nil)
    assert @user.granted?(:planto)
    assert @user.granted?(:planto, hub: @hub)
  end
end
