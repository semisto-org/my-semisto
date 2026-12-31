require "test_helper"

# #795 — deux règles qui n'en font qu'une : chez Basecamp l'appartenance au
# salon SUIT l'appartenance au projet, et un message arrivant après un long
# silence pousse tout le monde (« la salle se réveille »). Chez nous, un salon
# dont personne n'avait cliqué la cloche restait muet, même après trois jours.
class CampfireWakeTest < ActionDispatch::IntegrationTest
  setup do
    @author = users(:one)
    @member = users(:two)
    @hub = hubs(:wallonie)
    @author.update!(full_name: "Michael Brasseur") if @author.composed_name.blank?
    @member.update!(full_name: "Maïlys Vanloo") if @member.composed_name.blank?
    sign_in_as @author
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @author)
    [ @author, @member ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @recording = @project.install_tool!(kind: "campfire", name: "Chat", creator: @author).root_recording
    @campfire = @recording.recordable
  end

  def chats(user) = Notification.where(recipient: user, kind: "chat")

  test "installer un Chat abonne les membres du projet" do
    assert @recording.subscribed?(@author)
    assert @recording.subscribed?(@member)
  end

  test "un nouveau membre est abonné aux salons existants, et désabonné en partant" do
    new = User.create!(email_address: "nouveau-chat@terranova.test", full_name: "Nadia Nouvelle",
                           kind: "human", password: "password")
    Membership.find_or_create_by!(user: new, hub: @hub) { |m| m.role = "member" }

    membership = @project.project_memberships.create!(user: new)
    assert @recording.reload.subscribed?(new), "arriver dans le projet abonne au salon"

    membership.destroy!
    assert_not @recording.reload.subscribed?(new), "partir retire l'abonnement"
  end

  test "un message après 7 h de silence réveille le projet" do
    @campfire.update_column(:last_activity_at, 7.hours.ago)

    assert_difference -> { chats(@member).count }, 1 do
      @campfire.lines.create!(creator: @author, body: "On reprend le chantier lundi ?")
    end
  end

  # La preuve que le réveil vise le PROJET et pas les abonnés : la personne qui
  # a coupé la cloche est quand même prévenue au réveil.
  test "le réveil atteint un membre non abonné" do
    Subscription.where(subscribable: @recording, user_id: @member.id).destroy_all
    assert_not @recording.subscribed?(@member)
    @campfire.update_column(:last_activity_at, 7.hours.ago)

    assert_difference -> { chats(@member).count }, 1 do
      @campfire.lines.create!(creator: @author, body: "Quelqu'un ?")
    end
  end

  test "un message 5 minutes après le précédent ne réveille personne de neuf" do
    @campfire.update_column(:last_activity_at, 5.minutes.ago)
    Subscription.where(subscribable: @recording, user_id: @member.id).destroy_all

    assert_no_difference -> { chats(@member).count } do
      @campfire.lines.create!(creator: @author, body: "…et aussi ceci")
    end
  end

  test "chaque ligne entretient last_activity_at" do
    assert_nil @campfire.reload.last_activity_at
    row = @campfire.lines.create!(creator: @author, body: "Première.")
    assert_equal row.created_at.to_i, @campfire.reload.last_activity_at.to_i
  end

  test "un salon qui n'a jamais parlé compte comme endormi" do
    assert_nil @campfire.last_activity_at
    Subscription.where(subscribable: @recording, user_id: @member.id).destroy_all

    assert_difference -> { chats(@member).count }, 1 do
      @campfire.lines.create!(creator: @author, body: "J'inaugure le salon.")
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

    assert_no_difference -> { chats(@author).count } do
      @campfire.lines.create!(creator: @author, body: "Je note pour moi.")
    end
  end
end
