require "test_helper"

# Les notifications du salon et des réponses, gardées au niveau du modèle depuis
# le retrait de la Messagerie v1 (2026-12) : les anciens bancs les jouaient par
# les routes v1 retirées ; la Messagerie React passe par l'API, qui crée les
# mêmes lignes (`CampfireLine`), donc les mêmes notifications.
class MessagingNotificationsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @author = users(:one)
    @member = users(:two)
    @author.update!(full_name: "Michael Brasseur") if @author.composed_name.blank?
    @member.update!(full_name: "Maïlys Vanloo") if @member.composed_name.blank?
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @author)
    [ @author, @member ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @channel = @project.install_tool!(kind: "campfire", name: "Chat", creator: @author).root_recording
    @campfire = @channel.recordable
    @campfire.update_column(:last_activity_at, Time.current)
  end

  def notifs(user, kind) = Notification.where(recipient: user, kind: kind)

  test "une ligne prévient les abonnés du salon, jamais son auteur" do
    assert_difference -> { notifs(@member, "chat").count }, 1 do
      @campfire.lines.create!(creator: @author, body: "On enfourne à 9h")
    end
    assert_equal 0, notifs(@author, "chat").count
  end

  test "qui ne suit pas le salon ne reçoit rien" do
    Subscription.where(subscribable: @channel, user_id: @member.id).destroy_all
    assert_no_difference -> { notifs(@member, "chat").count } do
      @campfire.lines.create!(creator: @author, body: "On enfourne à 9h")
    end
  end

  test "le bavardage est coalescé : une seule notification par fenêtre" do
    assert_difference -> { notifs(@member, "chat").count }, 1 do
      3.times { |i| @campfire.lines.create!(creator: @author, body: "ligne #{i}") }
    end
  end

  test "répondre à quelqu'un le prévient, même sans suivre le salon, à chaque réponse" do
    Subscription.where(subscribable: @channel, user_id: @member.id).destroy_all
    origin = @campfire.lines.create!(creator: @member, body: "Qui apporte les semis ?")
    assert_difference -> { notifs(@member, "chat").count }, 2 do
      @campfire.lines.create!(creator: @author, body: "Moi", reply_to: origin)
      @campfire.lines.create!(creator: @author, body: "Et les godets aussi", reply_to: origin)
    end
  end

  test "se répondre à soi-même ne prévient personne" do
    origin = @campfire.lines.create!(creator: @author, body: "Note")
    assert_no_difference -> { notifs(@author, "chat").count } do
      @campfire.lines.create!(creator: @author, body: "Suite", reply_to: origin)
    end
  end

  test "citer la personne à qui l'on répond ne donne qu'une voix : la mention" do
    origin = @campfire.lines.create!(creator: @member, body: "Qui apporte les semis ?")
    assert_difference -> { notifs(@member, "mention").count }, 1 do
      assert_no_difference -> { notifs(@member, "chat").count } do
        @campfire.lines.create!(creator: @author, body: "@#{@member.composed_name} moi", reply_to: origin)
      end
    end
  end

  test "supprimer la ligne citée n'emporte pas les réponses" do
    origin = @campfire.lines.create!(creator: @member, body: "Qui apporte les semis ?")
    answer = @campfire.lines.create!(creator: @author, body: "Moi", reply_to: origin)
    origin.destroy!
    assert CampfireLine.exists?(answer.id)
    assert_nil answer.reload.reply_to_id
  end

  test "booster une ligne prévient son auteur, une seule fois dans la fenêtre" do
    @author.enable_boost_notifications!
    row = @campfire.lines.create!(creator: @author, body: "Bravo")
    other = @campfire.lines.create!(creator: @author, body: "Et ça aussi")
    assert_difference -> { notifs(@author, "boost").count }, 1 do
      row.boost!(booster: @member, content: "🙌")
      other.boost!(booster: @member, content: "👏")
    end
  end

  test "les boosts restent opt-in, et se booster soi-même ne prévient pas" do
    row = @campfire.lines.create!(creator: @author, body: "Bravo")
    @author.disable_boost_notifications!
    assert_no_difference -> { notifs(@author, "boost").count } do
      row.boost!(booster: @member, content: "🙌")
    end
    @author.enable_boost_notifications!
    assert_no_difference -> { notifs(@author, "boost").count } do
      row.boost!(booster: @author, content: "🙌")
    end
  end
end
