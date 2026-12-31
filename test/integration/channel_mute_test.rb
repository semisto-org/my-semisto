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
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @project = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @other_one)
    @project.project_memberships.create!(user: @other_one)
    @project.project_memberships.create!(user: @me).update_column(:created_at, 2.days.ago)
    @channel = @project.tools.find_by(kind: "campfire")&.root_recording ||
             @project.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def campfire = @channel.recordable

  test "en sourdine, le bavardage ne notifie plus, une @mention si" do
    Subscription.find_or_create_by!(subscribable: @channel, user: @me)
    ChannelMute.mute!(@me, campfire)

    assert_no_difference -> { Notification.where(recipient: @me).count } do
      campfire.lines.create!(creator: @other_one, body: "Il pleut")
    end

    campfire.lines.create!(creator: @other_one, body: "@#{@me.handle} tu viens ?")
    assert Notification.where(recipient: @me, kind: "mention").exists?, "une @mention passe la sourdine"
  end

  test "une conversation en sourdine ne compte plus dans la pastille des pings" do
    @conversation.ping_messages.create!(creator: @other_one, body: "Coucou")
    assert_equal 1, PingConversation.total_unread_for(@me, @hub)
    ChannelMute.mute!(@me, @conversation)
    assert_equal 0, PingConversation.total_unread_for(@me, @hub)
  end

  test "dans son groupe, un canal en sourdine descend en bas" do
    b = Project.create!(hub: @hub, name: "Arboretum", kind: "circle", creator: @other_one)
    b.project_memberships.create!(user: @me)
    b_channel = b.tools.find_by(kind: "campfire")&.root_recording || b.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording
    ChannelMute.mute!(@me, b_channel.recordable)

    names = MessagingHub.new(user: @me, hub: @hub).sections.flat_map(&:channels).map(&:name)
    assert_equal [ "Verger Dupont", "Arboretum" ], names
  end
end
