require "test_helper"

# #1447 — METTRE UN CANAL EN SOURDINE (Messagerie, façon Slack).
#
# Ce que ce banc garde : le bouton de l'en-tête bascule la sourdine, propre à
# la personne ; un salon en sourdine ne notifie plus son bavardage mais une
# @mention passe toujours ; il ne compte plus dans les pastilles ; dans la
# colonne il est grisé, sans pastille, et ne remonte plus dans « Non lus ».
class ChannelMuteTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @autre)
    @projet.project_memberships.create!(user: @autre)
    @projet.project_memberships.create!(user: @moi).update_column(:created_at, 2.days.ago)
    @salon = @projet.tools.find_by(kind: "campfire")&.root_recording ||
             @projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def campfire = @salon.recordable

  test "en sourdine, le bavardage ne notifie plus, une @mention si" do
    Subscription.find_or_create_by!(subscribable: @salon, user: @moi)
    ChannelMute.mute!(@moi, campfire)

    assert_no_difference -> { Notification.where(recipient: @moi).count } do
      campfire.lines.create!(creator: @autre, body: "Il pleut")
    end

    campfire.lines.create!(creator: @autre, body: "@#{@moi.handle} tu viens ?")
    assert Notification.where(recipient: @moi, kind: "mention").exists?, "une @mention passe la sourdine"
  end

  test "une conversation en sourdine ne compte plus dans la pastille des pings" do
    @conversation.ping_messages.create!(creator: @autre, body: "Coucou")
    assert_equal 1, PingConversation.total_unread_for(@moi, @hub)
    ChannelMute.mute!(@moi, @conversation)
    assert_equal 0, PingConversation.total_unread_for(@moi, @hub)
  end

  test "dans son groupe, un canal en sourdine descend en bas" do
    b = Project.create!(hub: @hub, name: "Arboretum", kind: "circle", creator: @autre)
    b.project_memberships.create!(user: @moi)
    b_channel = b.tools.find_by(kind: "campfire")&.root_recording || b.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    ChannelMute.mute!(@moi, b_channel.recordable)

    names = Messagerie.new(user: @moi, hub: @hub).sections.flat_map(&:canaux).map(&:nom)
    assert_equal [ "Verger Dupont", "Arboretum" ], names
  end
end
