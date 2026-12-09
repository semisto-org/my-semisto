require "application_system_test_case"

# #798 — la @mention d'un GROUPE dans un salon notifie tout le groupe présent.
# Ce banc montre le RÉSULTAT à l'écran : la ligne citant @jardin-foret, et la
# notification « mention » qu'elle a produite chez un membre du groupe qui
# n'avait jamais été cité nommément. Source de la capture de la PR.
class GroupMentionChatTest < ApplicationSystemTestCase
  setup do
    @auteur = users(:one)
    @auteur.update!(full_name: "Michael Brasseur")
    # Hub ÉPINGLÉ : `users(:one)` est admin de deux hubs, et le hub courant d'une
    # session est la première appartenance de la personne — pas celle du décor.
    # Wallonie est le seul hub de `users(:two)`, donc le seul où la session de la
    # personne citée ouvrira ce salon.
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @auteur, hub: @hub) { |m| m.role = "admin" }
    @citee = users(:two)
    @citee.update!(full_name: "Marie Dupont")
    Membership.find_or_create_by!(user: @citee, hub: @hub) { |m| m.role = "member" }

    @groupe = Group.create!(hub: @hub, name: "Jardin-forêt")
    [ @auteur, @citee ].each { |u| @groupe.group_memberships.create!(user: u) }

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @auteur)
    [ @auteur, @citee ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @auteur).root_recording.recordable
  end

  test "citer un groupe dans le salon prévient ses membres présents" do
    ligne = @campfire.lines.create!(creator: @auteur, body: "@jardin-foret on se retrouve à 14 h au verger ?")

    # La citation de groupe a produit la mention — sans que personne ne soit
    # nommé individuellement. C'est exactement ce que #798 ajoute.
    assert_equal [ @citee.id ], ligne.mentions.pluck(:mentioned_user_id)
    assert_equal 1, Notification.where(recipient: @citee, kind: "mention").count

    # Vue par la personne citée : le salon, puis la notification qu'elle a reçue.
    sign_in_as @citee
    visit messagerie_salon_path(@campfire.recording)
    assert_text "on se retrouve à 14 h au verger"
    screenshot_fullpage("798-chat-mention-groupe")

    js_click "[data-testid=cadre-notifications]"
    assert_selector "[data-testid=notif-section-new-for-you]"
    assert_text "Michael"
    screenshot_fullpage("798-notification-recue-via-groupe")
  end
end
