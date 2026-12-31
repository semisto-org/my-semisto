require "test_helper"

# v2 : le temps réel de la Messagerie. L'abonnement rejoue les accès de
# l'écran : mon hub, un canal que je peux lire, une conversation dont je suis
# participant. Tout le reste est refusé, sans rien apprendre de ce qui existe.
class MessagerieChannelTest < ActionCable::Channel::TestCase
  tests MessagerieChannel

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @tiers = User.create!(email_address: "tiers-cable@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: @tiers, hub: @hub, role: "member")
    stub_connection current_user: @moi
  end

  def projet(name, membre: true, hub: @hub)
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.project_memberships.create!(user: @moi) if membre
      p
    end
  end

  def salon(p) = Current.set(user: @autre, hub: p.hub) { p.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording }

  test "la colonne seule : mon flux personnel, dans ce hub" do
    subscribe hub_id: @hub.id
    assert subscription.confirmed?
    assert_has_stream Messagerie::Diffusion.personnel(@moi, @hub)
  end

  test "un canal que je peux lire : son flux, en plus du mien" do
    orchard = salon(projet("Verger"))
    subscribe hub_id: @hub.id, lieu: "canal", id: orchard.id
    assert subscription.confirmed?
    assert_has_stream Messagerie::Diffusion.conversation("canal", orchard.id)
    assert_has_stream Messagerie::Diffusion.personnel(@moi, @hub)
  end

  test "un message direct dont je suis participant : son flux" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    subscribe hub_id: @hub.id, lieu: "direct", id: conv.id
    assert subscription.confirmed?
    assert_has_stream Messagerie::Diffusion.conversation("direct", conv.id)
  end

  test "refus : la conversation d'autrui, un canal jeté, un lieu inconnu" do
    other_conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, @tiers ])
    subscribe hub_id: @hub.id, lieu: "direct", id: other_conv.id
    assert subscription.rejected?

    discarded = salon(projet("Jeté"))
    discarded.trash!
    subscribe hub_id: @hub.id, lieu: "canal", id: discarded.id
    assert subscription.rejected?

    subscribe hub_id: @hub.id, lieu: "autre", id: 1
    assert subscription.rejected?
  end

  test "refus : un autre hub, qu'il soit le mien ou non, ne laisse pas passer ses conversations" do
    elsewhere = hubs(:catalunya)
    stub_connection current_user: @tiers
    subscribe hub_id: elsewhere.id
    assert subscription.rejected?, "pas membre de ce hub"

    stub_connection current_user: @moi
    Membership.find_or_create_by!(user: @moi, hub: elsewhere) { |m| m.role = "member" }
    far = salon(projet("Lointain", hub: elsewhere))
    # Le canal d'un hub, demandé sous un autre de mes hubs : refusé.
    subscribe hub_id: @hub.id, lieu: "canal", id: far.id
    assert subscription.rejected?
    conv = PingConversation.one_on_one(hub: elsewhere, users: [ @moi, @autre ])
    subscribe hub_id: @hub.id, lieu: "direct", id: conv.id
    assert subscription.rejected?
  end
end
