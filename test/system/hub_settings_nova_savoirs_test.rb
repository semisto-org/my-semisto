require "application_system_test_case"

# ISC-620 (#777) — LE GESTE COMPLET, dans un vrai navigateur : une admin de hub
# ouvre « Paramètres du hub → Savoirs de Nova », écrit un savoir dans l'éditeur
# Lexxy, le voit à l'index, le coupe, le rallume.
#
# C'est la preuve qui répond à la question que Michael posera devant l'écran :
# « est-ce qu'une personne de Semisto, sans développeur, peut écrire ce que Nova
# sait ? » — et l'éditeur riche est justement la pièce qu'aucun test de
# contrôleur ne sait exercer.
class HubSettingsNovaSavoirsTest < ApplicationSystemTestCase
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
  def bascule_sur_le_hub!
    visit hubs_path
    within("[data-testid=hub-list] li", text: @hub.name) { click_button I18n.t("hubs.switch") }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def ligne_de(skill) = "[data-testid=nova-savoir][data-nova-skill-id='#{skill.id}']"

  test "une admin écrit un savoir en Lexxy, le voit, le coupe et le rallume" do
    sign_in_as @user
    bascule_sur_le_hub!

    # ── L'entrée : la carte du tableau de bord des paramètres du hub
    visit hub_settings_root_path
    # La carte est SOUS LE PLI du tableau de bord : `js_click` est la parade du
    # dépôt pour un déclencheur qu'il faut d'abord amener à l'écran (#1042).
    js_click("[data-testid=hub-settings-nova-skills-link]")
    assert_selector "h1", text: I18n.t("nova_skills.titre"), wait: ATTENTE_SERVEUR

    # Ce dont le hub hérite se lit, et ne s'édite pas d'ici.
    assert_selector "[data-testid=nova-savoir-global]", text: "Comment fonctionne Terranova"

    # ── Écrire un savoir, corps compris
    cliquer_volatil!("[data-testid=nova-skill-new]")
    fill_in "nova_skill[title]", with: "Tarifs de la pépinière"
    fill_in "nova_skill[usage]", with: "quand on demande un prix"
    frapper_dans_lediteur!("[data-testid=nova-skill-body] [contenteditable]",
                           "Un scion greffé : 12 €. Un porte-greffe : 4 €.",
                           extrait: "Un scion greffé")
    click_button I18n.t("ui.ajouter")

    assert_text I18n.t("flash.nova_skills.ajoute"), wait: ATTENTE_SERVEUR
    skill = NovaSkill.find_by!(hub: @hub, title: "Tarifs de la pépinière")
    assert_includes skill.corps, "Un scion greffé : 12 €.", "le corps Lexxy est bien arrivé en base"

    ligne = find(ligne_de(skill), wait: ATTENTE_SERVEUR)
    assert ligne.has_text?("quand on demande un prix"), "l'index dit quand utiliser le savoir"
    assert ligne.has_selector?("[data-testid=nova-savoir-maj]"), "…et quand il a été modifié"

    # ── Les captures jointes à la PR (l'écran plein, desktop puis mobile)
    screenshot_fullpage("777-nova-savoirs")

    # ── Couper depuis l'index, sans ouvrir le formulaire
    within(ligne_de(skill)) { click_button I18n.t("nova_skills.couper") }
    assert_text I18n.t("flash.nova_skills.coupe"), wait: ATTENTE_SERVEUR
    attendre_en_base!("le savoir n'a pas été coupé") { !skill.reload.enabled }
    assert_selector "#{ligne_de(skill)} [data-testid=nova-savoir-coupe]"

    # ── …et le rallumer
    within(ligne_de(skill)) { click_button I18n.t("nova_skills.activer") }
    assert_text I18n.t("flash.nova_skills.active"), wait: ATTENTE_SERVEUR
    attendre_en_base!("le savoir n'a pas été rallumé") { skill.reload.enabled }
    assert_no_selector "#{ligne_de(skill)} [data-testid=nova-savoir-coupe]"
  end
end
