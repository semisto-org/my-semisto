require "test_helper"

# #797 — le salon devient « streamy » comme celui de Basecamp : une correction
# ou une suppression disparaît pour tout le monde sans rechargement, un boost
# apparaît en direct. Et booster PRÉVIENT l'auteur — jusqu'ici on réagissait à
# un message que son auteur ne voyait jamais.
class ChatRealtimeAndBoostsTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @auteur = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @auteur.update!(full_name: "Michael Brasseur") if @auteur.composed_name.blank?
    @autre.update!(full_name: "Maïlys Vanloo") if @autre.composed_name.blank?
    sign_in_as @auteur
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @auteur)
    [ @auteur, @autre ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @recording = @project.install_tool!(kind: "campfire", name: "Chat", creator: @auteur).root_recording
    @campfire = @recording.recordable
    @ligne = @campfire.lines.create!(creator: @auteur, body: "On enfourne à 9h")
    # Les notifications de boost sont OPT-IN partout (ISC-189) : le chat et les
    # pings suivent la même règle que la spine, pas une plus laxiste.
    @auteur.enable_boost_notifications!
  end

  def flux = Turbo::StreamsChannel.send(:stream_name_from, @campfire)

  test "corriger une ligne la rediffuse" do
    assert_broadcasts flux, 1 do
      patch campfire_campfire_line_path(@recording, @ligne), params: { campfire_line: { body: "On enfourne à 10h" } }
    end
  end

  test "supprimer une ligne la retire chez tout le monde" do
    assert_broadcasts flux, 1 do
      delete campfire_campfire_line_path(@recording, @ligne)
    end
    assert_not CampfireLine.exists?(@ligne.id)
  end

  test "booster rediffuse la ligne, et débooster aussi" do
    sign_in_as @autre
    post switch_hub_path(@hub)

    assert_broadcasts flux, 1 do
      post boost_campfire_campfire_line_path(@recording, @ligne, content: "🙌")
    end
    boost = @ligne.boosts.last

    assert_broadcasts flux, 1 do
      delete remove_boost_campfire_campfire_line_path(@recording, @ligne, boost_id: boost.id)
    end
    assert_not Boost.exists?(boost.id)
  end

  test "booster une ligne de chat prévient son auteur, coalescé 3 h" do
    sign_in_as @autre
    post switch_hub_path(@hub)

    assert_difference -> { Notification.where(recipient: @auteur, kind: "boost").count }, 1 do
      post boost_campfire_campfire_line_path(@recording, @ligne, content: "🙌")
    end

    # Un second boost dans la fenêtre ne redérange pas.
    autre_ligne = @campfire.lines.create!(creator: @auteur, body: "et le pain ?")
    assert_no_difference -> { Notification.where(recipient: @auteur, kind: "boost").count } do
      post boost_campfire_campfire_line_path(@recording, autre_ligne, content: "👏")
    end
  end

  test "les notifications de boost restent opt-in, comme sur la spine" do
    @auteur.disable_boost_notifications!
    sign_in_as @autre
    post switch_hub_path(@hub)

    assert_no_difference -> { Notification.where(recipient: @auteur, kind: "boost").count } do
      post boost_campfire_campfire_line_path(@recording, @ligne, content: "🙌")
    end
  end

  test "se booster soi-même ne se notifie pas" do
    assert_no_difference -> { Notification.where(recipient: @auteur, kind: "boost").count } do
      post boost_campfire_campfire_line_path(@recording, @ligne, content: "🙌")
    end
  end

  # Le point délicat de l'issue : un ping n'a pas de recording. Sans
  # `notifications.hub_id`, la notification existait mais restait invisible —
  # la portée hub l'excluait par sa jointure même.
  test "booster un message de ping prévient son auteur, et la notification est VISIBLE" do
    conversation = PingConversation.create!(hub: @hub)
    [ @auteur, @autre ].each { |u| conversation.ping_participants.create!(user: u) }
    message = conversation.ping_messages.create!(creator: @auteur, body: "tu passes ce soir ?")

    assert_difference -> { Notification.where(recipient: @auteur, kind: "boost").count }, 1 do
      message.boost!(booster: @autre, content: "❤️")
    end

    notification = Notification.where(recipient: @auteur, kind: "boost").last
    assert_nil notification.recording, "un ping vit hors spine"
    assert_equal @hub, notification.hub
    assert_includes Notification.in_hub(@hub), notification, "elle doit être visible dans la sidebar du hub"
  end

  test "une notification de spine porte toujours son hub, sans qu'on le lui donne" do
    notification = Notification.create!(recipient: @autre, actor: @auteur, recording: @recording, kind: "comment")
    assert_equal @hub, notification.hub
  end

  test "la portée hub ne laisse pas passer le hub voisin" do
    autre_hub = Hub.create!(name: "Bruxelles", slug: "bxl-#{SecureRandom.hex(3)}")
    voisine = Notification.create!(recipient: @autre, actor: @auteur, kind: "boost", hub: autre_hub)

    assert_not_includes Notification.in_hub(@hub), voisine
  end
end
