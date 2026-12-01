require "test_helper"

# #795 — deux règles qui n'en font qu'une : chez Basecamp l'appartenance au
# salon SUIT l'appartenance au projet, et un message arrivant après un long
# silence pousse tout le monde (« la salle se réveille »). Chez nous, un salon
# dont personne n'avait cliqué la cloche restait muet, même après trois jours.
class CampfireWakeTest < ActionDispatch::IntegrationTest
  setup do
    @auteur = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @auteur.update!(full_name: "Michael Brasseur") if @auteur.composed_name.blank?
    @membre.update!(full_name: "Maïlys Vanloo") if @membre.composed_name.blank?
    sign_in_as @auteur
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @auteur)
    [ @auteur, @membre ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @recording = @project.install_tool!(kind: "campfire", name: "Chat", creator: @auteur).root_recording
    @campfire = @recording.recordable
  end

  def chats(user) = Notification.where(recipient: user, kind: "chat")

  test "installer un Chat abonne les membres du projet" do
    assert @recording.subscribed?(@auteur)
    assert @recording.subscribed?(@membre)
  end

  test "un nouveau membre est abonné aux salons existants, et désabonné en partant" do
    nouveau = User.create!(email_address: "nouveau-chat@terranova.test", full_name: "Nadia Nouvelle",
                           kind: "human", password: "password")
    Membership.find_or_create_by!(user: nouveau, hub: @hub) { |m| m.role = "member" }

    adhesion = @project.project_memberships.create!(user: nouveau)
    assert @recording.reload.subscribed?(nouveau), "arriver dans le projet abonne au salon"

    adhesion.destroy!
    assert_not @recording.reload.subscribed?(nouveau), "partir retire l'abonnement"
  end

  test "un message après 7 h de silence réveille le projet" do
    @campfire.update_column(:last_activity_at, 7.hours.ago)

    assert_difference -> { chats(@membre).count }, 1 do
      @campfire.lines.create!(creator: @auteur, body: "On reprend le chantier lundi ?")
    end
  end

  # La preuve que le réveil vise le PROJET et pas les abonnés : la personne qui
  # a coupé la cloche est quand même prévenue au réveil.
  test "le réveil atteint un membre non abonné" do
    Subscription.where(subscribable: @recording, user_id: @membre.id).destroy_all
    assert_not @recording.subscribed?(@membre)
    @campfire.update_column(:last_activity_at, 7.hours.ago)

    assert_difference -> { chats(@membre).count }, 1 do
      @campfire.lines.create!(creator: @auteur, body: "Quelqu'un ?")
    end
  end

  test "un message 5 minutes après le précédent ne réveille personne de neuf" do
    @campfire.update_column(:last_activity_at, 5.minutes.ago)
    Subscription.where(subscribable: @recording, user_id: @membre.id).destroy_all

    assert_no_difference -> { chats(@membre).count } do
      @campfire.lines.create!(creator: @auteur, body: "…et aussi ceci")
    end
  end

  test "chaque ligne entretient last_activity_at" do
    assert_nil @campfire.reload.last_activity_at
    ligne = @campfire.lines.create!(creator: @auteur, body: "Première.")
    assert_equal ligne.created_at.to_i, @campfire.reload.last_activity_at.to_i
  end

  test "un salon qui n'a jamais parlé compte comme endormi" do
    assert_nil @campfire.last_activity_at
    Subscription.where(subscribable: @recording, user_id: @membre.id).destroy_all

    assert_difference -> { chats(@membre).count }, 1 do
      @campfire.lines.create!(creator: @auteur, body: "J'inaugure le salon.")
    end
  end

  # Décision #795 : un réveil est une interruption large. Une intégration qui
  # publie à 3 h du matin ne doit pas réveiller tout le projet.
  test "une ligne de chatbot ne réveille pas la salle" do
    chatbot = Chatbot.create!(campfire: @campfire, name: "Météo")
    @campfire.update_column(:last_activity_at, 7.hours.ago)

    assert_no_difference -> { Notification.where(kind: "chat").count } do
      @campfire.lines.create!(chatbot: chatbot, body: "Gelée annoncée cette nuit.")
    end
  end

  test "l'auteur ne se réveille pas lui-même" do
    @campfire.update_column(:last_activity_at, 7.hours.ago)

    assert_no_difference -> { chats(@auteur).count } do
      @campfire.lines.create!(creator: @auteur, body: "Je note pour moi.")
    end
  end
end
