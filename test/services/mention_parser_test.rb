require "test_helper"

class MentionParserTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other = hubs(:catalunya)
    @one = users(:one)    # one@example.com → @one, member of wallonie
    @two = users(:two)    # two@example.com → @two, member of wallonie
  end

  test "resolves a personal @handle to a hub member" do
    users = MentionParser.new(hub: @hub, text: "Salut @one, regarde ça").users
    assert_equal [ @one ], users
  end

  test "ignores handles that are not members of this hub" do
    # users(:two) is a member of wallonie; build someone only in catalunya
    stranger = User.create!(email_address: "stranger@example.com", password: "x", full_name: "Stranger")
    Membership.create!(user: stranger, hub: @other, role: "member")
    users = MentionParser.new(hub: @hub, text: "@stranger coucou").users
    assert_empty users
  end

  # ISC-46 — a @group expands to its members.
  test "expands a @group to all its members" do
    g = @hub.groups.create!(name: "Cercle Design")
    g.users << @one << @two
    users = MentionParser.new(hub: @hub, text: "Réunion @cercle-design demain").users
    assert_includes users, @one
    assert_includes users, @two
  end

  test "a group only resolves within its own hub" do
    g = @other.groups.create!(name: "Cercle Design")
    g.users << @one
    assert_empty MentionParser.new(hub: @hub, text: "@cercle-design").users
  end

  test "dedupes when a user is mentioned directly and via a group" do
    g = @hub.groups.create!(name: "Team")
    g.users << @one
    users = MentionParser.new(hub: @hub, text: "@one and @team").users
    assert_equal [ @one ], users
  end
end
