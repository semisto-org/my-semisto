require "test_helper"

# Les notifications du salon et des réponses, gardées au niveau du modèle depuis
# le retrait de la Messagerie v1 (2026-12) : les anciens bancs les jouaient par
# les routes v1 retirées ; la Messagerie React passe par l'API, qui crée les
# mêmes lignes (`CampfireLine`), donc les mêmes notifications.
class MessagerieNotificationsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @auteur = users(:one)
    @membre = users(:two)
    @auteur.update!(full_name: "Michael Brasseur") if @auteur.composed_name.blank?
    @membre.update!(full_name: "Maïlys Vanloo") if @membre.composed_name.blank?
    @projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @auteur)
    [ @auteur, @membre ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    @salon = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @auteur).root_recording
    @campfire = @salon.recordable
    @campfire.update_column(:last_activity_at, Time.current)
  end

  def notifs(user, kind) = Notification.where(recipient: user, kind: kind)

  test "une ligne prévient les abonnés du salon, jamais son auteur" do
    assert_difference -> { notifs(@membre, "chat").count }, 1 do
      @campfire.lines.create!(creator: @auteur, body: "On enfourne à 9h")
    end
    assert_equal 0, notifs(@auteur, "chat").count
  end

  test "qui ne suit pas le salon ne reçoit rien" do
    Subscription.where(subscribable: @salon, user_id: @membre.id).destroy_all
    assert_no_difference -> { notifs(@membre, "chat").count } do
      @campfire.lines.create!(creator: @auteur, body: "On enfourne à 9h")
    end
  end

  test "le bavardage est coalescé : une seule notification par fenêtre" do
    assert_difference -> { notifs(@membre, "chat").count }, 1 do
      3.times { |i| @campfire.lines.create!(creator: @auteur, body: "ligne #{i}") }
    end
  end

  test "répondre à quelqu'un le prévient, même sans suivre le salon, à chaque réponse" do
    Subscription.where(subscribable: @salon, user_id: @membre.id).destroy_all
    origine = @campfire.lines.create!(creator: @membre, body: "Qui apporte les semis ?")
    assert_difference -> { notifs(@membre, "chat").count }, 2 do
      @campfire.lines.create!(creator: @auteur, body: "Moi", reply_to: origine)
      @campfire.lines.create!(creator: @auteur, body: "Et les godets aussi", reply_to: origine)
    end
  end

  test "se répondre à soi-même ne prévient personne" do
    origine = @campfire.lines.create!(creator: @auteur, body: "Note")
    assert_no_difference -> { notifs(@auteur, "chat").count } do
      @campfire.lines.create!(creator: @auteur, body: "Suite", reply_to: origine)
    end
  end

  test "citer la personne à qui l'on répond ne donne qu'une voix : la mention" do
    origine = @campfire.lines.create!(creator: @membre, body: "Qui apporte les semis ?")
    assert_difference -> { notifs(@membre, "mention").count }, 1 do
      assert_no_difference -> { notifs(@membre, "chat").count } do
        @campfire.lines.create!(creator: @auteur, body: "@#{@membre.composed_name} moi", reply_to: origine)
      end
    end
  end

  test "supprimer la ligne citée n'emporte pas les réponses" do
    origine = @campfire.lines.create!(creator: @membre, body: "Qui apporte les semis ?")
    reponse = @campfire.lines.create!(creator: @auteur, body: "Moi", reply_to: origine)
    origine.destroy!
    assert CampfireLine.exists?(reponse.id)
    assert_nil reponse.reload.reply_to_id
  end

  test "booster une ligne prévient son auteur, une seule fois dans la fenêtre" do
    @auteur.enable_boost_notifications!
    ligne = @campfire.lines.create!(creator: @auteur, body: "Bravo")
    autre = @campfire.lines.create!(creator: @auteur, body: "Et ça aussi")
    assert_difference -> { notifs(@auteur, "boost").count }, 1 do
      ligne.boost!(booster: @membre, content: "🙌")
      autre.boost!(booster: @membre, content: "👏")
    end
  end

  test "les boosts restent opt-in, et se booster soi-même ne prévient pas" do
    ligne = @campfire.lines.create!(creator: @auteur, body: "Bravo")
    @auteur.disable_boost_notifications!
    assert_no_difference -> { notifs(@auteur, "boost").count } do
      ligne.boost!(booster: @membre, content: "🙌")
    end
    @auteur.enable_boost_notifications!
    assert_no_difference -> { notifs(@auteur, "boost").count } do
      ligne.boost!(booster: @auteur, content: "🙌")
    end
  end
end
