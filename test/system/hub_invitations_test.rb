require "application_system_test_case"

# #812 : inviter plusieurs personnes au navigateur, dans l'écran React « Personnes et rôles » des
# Réglages du hub (la page v1 y renvoie). « Une autre personne » ajoute une rangée, l'invitation
# part en un envoi, puis l'étape « dans quels projets ? » pose les nouveaux venus.
class HubInvitationsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user)
    sign_in_as @user
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { click_button I18n.t("hubs.switch") }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  test "la page v1 mène à l'écran React, la personne y est listée avec son accès" do
    visit hub_settings_people_path
    assert_current_path "/app/hub/reglages/personnes", wait: ATTENTE_SERVEUR
    assert_selector "h2", text: "Personnes du hub", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=personne]", text: @user.email_address
  end

  test "inviter deux personnes d'un coup, avec un mot, puis les mettre dans un projet" do
    visit hub_settings_people_path
    assert_selector "h2", text: "Ajouter des personnes au hub", wait: ATTENTE_SERVEUR

    fill_in "invite-0-prenom", with: "Anne"
    fill_in "invite-0-nom", with: "Dubois"
    fill_in "invite-0-email", with: "anne@exemple.org"

    click_button "+ Une autre personne"
    assert_selector "[id=invite-1-email]", wait: ATTENTE_SERVEUR
    fill_in "invite-1-prenom", with: "Luc"
    fill_in "invite-1-nom", with: "Martin"
    fill_in "invite-1-email", with: "luc@exemple.org"

    fill_in "Un mot d'accompagnement", with: "On se voit lundi aux 4 Sources pour la mise en route."
    screenshot_responsive("812-inviter-plusieurs")
    click_button "Ajouter au hub"

    # L'étape « dans quels projets ? » enchaîne.
    assert_selector "h2", text: "Et maintenant, dans quels projets ?", wait: ATTENTE_SERVEUR
    assert_text "Anne Dubois et Luc Martin", wait: ATTENTE_SERVEUR
    assert_selector "label span[aria-hidden=true]", wait: ATTENTE_SERVEUR
    screenshot_responsive("812-dans-quels-projets")
    assert User.exists?(email_address: "anne@exemple.org")
    assert User.exists?(email_address: "luc@exemple.org")

    check "Verger nord"
    click_button "Ajouter aux projets"

    attendre_en_base!("l'affectation au projet n'a pas atterri") do
      @projet.reload.members.map(&:email_address).include?("anne@exemple.org")
    end
    assert_includes @projet.members.map(&:email_address), "luc@exemple.org"
  end
end
