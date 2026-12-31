require "test_helper"

# v2 : le temps réel de la Messagerie. L'abonnement rejoue les accès de
# l'écran : mon hub, un canal que je peux lire, une conversation dont je suis
# participant. Tout le reste est refusé, sans rien apprendre de ce qui existe.
class MessagingChannelTest < ActionCable::Channel::TestCase
  tests MessagingChannel

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @third_party = User.create!(email_address: "tiers-cable@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: @third_party, hub: @hub, role: "member")
    stub_connection current_user: @me
  end

  def project(name, member: true, hub: @hub)
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.create!(user: @other_one)
      p.project_memberships.create!(user: @me) if member
      p
    end
  end

  def room(p) = Current.set(user: @other_one, hub: p.hub) { p.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording }

  test "la colonne seule : mon flux personnel, dans ce hub" do
    subscribe hub_id: @hub.id
    assert subscription.confirmed?
    assert_has_stream MessagingHub::Diffusion.personal(@me, @hub)
  end

  test "un canal que je peux lire : son flux, en plus du mien" do
    orchard = room(project("Verger"))
    subscribe hub_id: @hub.id, location: "canal", id: orchard.id
    assert subscription.confirmed?
    assert_has_stream MessagingHub::Diffusion.conversation("canal", orchard.id)
    assert_has_stream MessagingHub::Diffusion.personal(@me, @hub)
  end

  test "un message direct dont je suis participant : son flux" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    subscribe hub_id: @hub.id, location: "direct", id: conv.id
    assert subscription.confirmed?
    assert_has_stream MessagingHub::Diffusion.conversation("direct", conv.id)
  end

  test "refus : la conversation d'autrui, un canal jeté, un lieu inconnu" do
    other_conv = PingConversation.one_on_one(hub: @hub, users: [ @other_one, @third_party ])
    subscribe hub_id: @hub.id, location: "direct", id: other_conv.id
    assert subscription.rejected?

    discarded = room(project("Jeté"))
    discarded.trash!
    subscribe hub_id: @hub.id, location: "canal", id: discarded.id
    assert subscription.rejected?

    subscribe hub_id: @hub.id, location: "autre", id: 1
    assert subscription.rejected?
  end

  test "refus : un autre hub, qu'il soit le mien ou non, ne laisse pas passer ses conversations" do
    elsewhere = hubs(:catalunya)
    stub_connection current_user: @third_party
    subscribe hub_id: elsewhere.id
    assert subscription.rejected?, "pas membre de ce hub"

    stub_connection current_user: @me
    Membership.find_or_create_by!(user: @me, hub: elsewhere) { |m| m.role = "member" }
    far = room(project("Lointain", hub: elsewhere))
    # Le canal d'un hub, demandé sous un autre de mes hubs : refusé.
    subscribe hub_id: @hub.id, location: "canal", id: far.id
    assert subscription.rejected?
    conv = PingConversation.one_on_one(hub: elsewhere, users: [ @me, @other_one ])
    subscribe hub_id: @hub.id, location: "direct", id: conv.id
    assert subscription.rejected?
  end
end

class FormerMessagingChannelNameTest < ActiveSupport::TestCase
  test "a tab opened before the renaming keeps its live updates" do
    assert_same MessagingChannel, "MessagerieChannel".safe_constantize
  end

  test "every channel the React app subscribes to exists on the server" do
    names = Rails.root.glob("frontend/src/**/*.{ts,tsx}").flat_map { |file| file.read.scan(/channel: "(\w+Channel)"/) }.flatten.uniq
    assert_includes names, "MessagingChannel"
    assert_empty names.reject { |name| name.safe_constantize&.<(ActionCable::Channel::Base) }
  end
end
