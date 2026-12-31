require "test_helper"

# #797 : booster PRÉVIENT l'auteur, jusqu'ici on réagissait à
# un message que son auteur ne voyait jamais.
class ChatRealtimeAndBoostsTest < ActionDispatch::IntegrationTest
  setup do
    @author = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @author.update!(full_name: "Michael Brasseur") if @author.composed_name.blank?
    @other_one.update!(full_name: "Maïlys Vanloo") if @other_one.composed_name.blank?
    sign_in_as @author
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @author)
    [ @author, @other_one ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @recording = @project.install_tool!(kind: "campfire", name: "Chat", creator: @author).root_recording
    @campfire = @recording.recordable
    @row = @campfire.lines.create!(creator: @author, body: "On enfourne à 9h")
    # Les notifications de boost sont OPT-IN partout (ISC-189) : le chat et les
    # pings suivent la même règle que la spine, pas une plus laxiste.
    @author.enable_boost_notifications!
  end

  test "booster une ligne de chat prévient son auteur, coalescé 3 h" do
    assert_difference -> { Notification.where(recipient: @author, kind: "boost").count }, 1 do
      @row.boost!(booster: @other_one, content: "🙌")
    end

    # Un second boost dans la fenêtre ne redérange pas.
    other_row = @campfire.lines.create!(creator: @author, body: "et le pain ?")
    assert_no_difference -> { Notification.where(recipient: @author, kind: "boost").count } do
      other_row.boost!(booster: @other_one, content: "👏")
    end
  end

  test "les notifications de boost restent opt-in, comme sur la spine" do
    @author.disable_boost_notifications!
    assert_no_difference -> { Notification.where(recipient: @author, kind: "boost").count } do
      @row.boost!(booster: @other_one, content: "🙌")
    end
  end

  test "se booster soi-même ne se notifie pas" do
    assert_no_difference -> { Notification.where(recipient: @author, kind: "boost").count } do
      @row.boost!(booster: @author, content: "🙌")
    end
  end

  # Le point délicat de l'issue : un ping n'a pas de recording. Sans
  # `notifications.hub_id`, la notification existait mais restait invisible —
  # la portée hub l'excluait par sa jointure même.
  test "booster un message de ping prévient son auteur, et la notification est VISIBLE" do
    conversation = PingConversation.create!(hub: @hub)
    [ @author, @other_one ].each { |u| conversation.ping_participants.create!(user: u) }
    message = conversation.ping_messages.create!(creator: @author, body: "tu passes ce soir ?")

    assert_difference -> { Notification.where(recipient: @author, kind: "boost").count }, 1 do
      message.boost!(booster: @other_one, content: "❤️")
    end

    notification = Notification.where(recipient: @author, kind: "boost").last
    assert_nil notification.recording, "un ping vit hors spine"
    assert_equal @hub, notification.hub
    assert_includes Notification.in_hub(@hub), notification, "elle doit être visible dans la sidebar du hub"
  end

  test "une notification de spine porte toujours son hub, sans qu'on le lui donne" do
    notification = Notification.create!(recipient: @other_one, actor: @author, recording: @recording, kind: "comment")
    assert_equal @hub, notification.hub
  end

  test "la portée hub ne laisse pas passer le hub voisin" do
    other_hub = Hub.create!(name: "Bruxelles", slug: "bxl-#{SecureRandom.hex(3)}")
    neighbour = Notification.create!(recipient: @other_one, actor: @author, kind: "boost", hub: other_hub)

    assert_not_includes Notification.in_hub(@hub), neighbour
  end
end
