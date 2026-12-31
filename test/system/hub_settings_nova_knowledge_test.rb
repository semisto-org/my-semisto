require "application_system_test_case"

# ISC-620 (#777), l'éditeur riche (Lexxy) du formulaire d'un savoir de Nova, dans un vrai
# navigateur : une admin de hub écrit un savoir, corps compris, et il arrive en base.
#
# L'index des savoirs est en React (la page v1 redirige) : la liste, couper et rallumer y sont
# prouvés par l'API (`api_parity_settings_test`, `hub_settings_nova_skills_test`) et par vitest
# (`NovaSettings.test.tsx`). Ce qui ne se prouve qu'ici, c'est l'éditeur Lexxy du formulaire v1
# (`nova_skills#new`, toujours servi : l'écran React y renvoie quand le corps porte une pièce jointe).
class HubSettingsNovaKnowledgeTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    # Ce dont le hub HÉRITE — la section en lecture seule doit le montrer.
    NovaSkill.create!(hub: nil, title: "Comment fonctionne Terranova",
                      usage: "quand on demande comment marche l'outil",
                      body: "<p>Tout est un enregistrement.</p>")
  end

  # `users(:one)` est admin de DEUX hubs (fixtures) et le hub courant retombe sur
  # « la première adhésion » : on choisit explicitement, par le vrai sélecteur.
  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { click_button I18n.t("hubs.switch") }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  test "une admin écrit un savoir en Lexxy et son corps arrive en base" do
    sign_in_as @user
    switched_to_hub!

    visit new_hub_settings_nova_skill_path(ancienne: 1)
    fill_in "nova_skill[title]", with: "Tarifs de la pépinière"
    fill_in "nova_skill[usage]", with: "quand on demande un prix"
    type_in_editor!("[data-testid=nova-skill-body] [contenteditable]",
                           "Un scion greffé : 12 €. Un porte-greffe : 4 €.",
                           excerpt: "Un scion greffé")
    screenshot_fullpage("777-nova-savoirs")
    click_button I18n.t("ui.ajouter")

    wait_for_database!("le savoir n'a pas été créé") { NovaSkill.exists?(hub: @hub, title: "Tarifs de la pépinière") }
    skill = NovaSkill.find_by!(hub: @hub, title: "Tarifs de la pépinière")
    assert_includes skill.plain_body, "Un scion greffé : 12 €.", "le corps Lexxy est bien arrivé en base"
    assert_equal "quand on demande un prix", skill.usage
  end
end
