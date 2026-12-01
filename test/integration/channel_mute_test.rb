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

  test "le bouton de l'en-tête met le salon en sourdine, puis le réactive" do
    get messagerie_salon_path(@salon)
    assert_select "[data-testid=messagerie-sourdine][data-sourdine=false]", text: /Mettre en sourdine/

    post messagerie_salon_sourdine_path(@salon)
    assert_redirected_to messagerie_salon_path(@salon)
    assert ChannelMute.muted?(@moi, campfire)
    assert_not ChannelMute.muted?(@autre, campfire), "la sourdine est propre à chacun"

    follow_redirect!
    assert_select "[data-testid=messagerie-sourdine][data-sourdine=true]", text: /Réactiver/
    assert_select "[data-testid=messagerie-canal][data-sourdine=true] [data-testid=messagerie-sourdine-icone]"

    delete messagerie_salon_sourdine_path(@salon)
    assert_not ChannelMute.muted?(@moi, campfire)
  end

  test "un message direct se met aussi en sourdine" do
    post messagerie_ping_sourdine_path(@conversation)
    assert_redirected_to messagerie_ping_path(@conversation)
    assert ChannelMute.muted?(@moi, @conversation)
  end

  test "on ne met pas en sourdine une conversation dont on n'est pas" do
    autre_conv = @hub.ping_conversations.create!
    autre_conv.ping_participants.create!(user: @autre)
    post messagerie_ping_sourdine_path(autre_conv)
    assert_response :not_found
    assert_equal 0, ChannelMute.count
  end

  test "en sourdine, le bavardage ne notifie plus, une @mention si" do
    Subscription.find_or_create_by!(subscribable: @salon, user: @moi)
    ChannelMute.mute!(@moi, campfire)

    assert_no_difference -> { Notification.where(recipient: @moi).count } do
      campfire.lines.create!(creator: @autre, body: "Il pleut")
    end

    campfire.lines.create!(creator: @autre, body: "@#{@moi.handle} tu viens ?")
    assert Notification.where(recipient: @moi, kind: "mention").exists?, "une @mention passe la sourdine"
  end

  test "un salon en sourdine ne compte plus, ni dans la pastille ni dans « Non lus »" do
    campfire.lines.create!(creator: @autre, body: "Un")
    campfire.lines.create!(creator: @autre, body: "Deux")
    assert_equal 2, Campfire.total_unread_for(@moi, @hub)

    ChannelMute.mute!(@moi, campfire)
    assert_equal 0, Campfire.total_unread_for(@moi, @hub)
    assert_equal 0, ReadingQueue.for(@moi, @hub).tally.chats, "ni dans « À lire » ni dans la My Bar"

    messagerie = Messagerie.new(user: @moi, hub: @hub)
    assert_empty messagerie.non_lus
    canal = messagerie.sections.flat_map(&:canaux).find { |c| c.recording == @salon }
    assert canal.sourdine
    assert_equal 2, canal.unread, "le compte reste connu, il n'est simplement plus affiché"

    get messagerie_path(liste: 1)
    assert_select "[data-testid=messagerie-canal][data-sourdine=true]" do
      assert_select "[data-testid=messagerie-non-lus]", 0
    end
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
    b_salon = b.tools.find_by(kind: "campfire")&.root_recording || b.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    ChannelMute.mute!(@moi, b_salon.recordable)

    noms = Messagerie.new(user: @moi, hub: @hub).sections.flat_map(&:canaux).map(&:nom)
    assert_equal [ "Verger Dupont", "Arboretum" ], noms
  end
end
