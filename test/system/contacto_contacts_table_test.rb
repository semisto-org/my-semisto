require "application_system_test_case"

# #264 — Contacto « annuaire vivant » : le tableau dense (tri, filtres, bascule d'accès
# My Semisto inline en Turbo Stream, ligne cliquable → fiche). Sert aussi à capturer les
# screenshots desktop + mobile joints à la PR (Directeur Design).
class ContactoContactsTableTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @hub = @admin.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @admin, interface: "contacto", hub: @hub)

    @org = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                                 email: "lea.martin264@example.com", region: "Namur")
    @lea.linked_organisations << @org
    @lea.tags << @hub.tags.create!(name: "bénévole")
    @karim = @hub.contacts.create!(kind: "person", first_name: "Karim", last_name: "Bensalah",
                                   email: "karim264@example.com")
  end

  # 2026-11-29 : rouge une passe sur deux, à un endroit chaque fois différent.
  # Mouchard posé sur les évènements Turbo : en revenant sur `/contacto/contacts`
  # (« Personnes », « Réinitialiser »), Turbo peint d'abord l'APERÇU de la page
  # tiré de son cache, puis la vraie page ~100 ms plus tard. L'aperçu porte déjà
  # le bon nombre de lignes : l'assertion passait dessus, et le geste suivant
  # tombait sur un DOM qui allait être remplacé (dialogue de confirmation jamais
  # ouvert, lien « Réinitialiser » introuvable). On attend donc la fin de
  # l'évènement `turbo:load` de la vraie page après chaque navigation, et les
  # clics passent par `js_click`, la parade du banc (#1042).
  test "the table lists contacts, switches persons / organisations, and toggles My Semisto access inline" do
    sign_in_as @admin
    visit contacto_contacts_path

    assert_selector "table[data-testid=contacts-table]"
    # Signal OBSERVABLE de fin de rendu : le nombre EXACT de lignes. Capybara attend
    # cet état avant d'asserter le contenu (pas de course sur du texte présent dans
    # plusieurs états, pas de sleep). Personnes par défaut (switch de tête, 2026-10-28).
    assert_selector "[data-testid=contact-row]", count: 2
    assert_text "Léa MARTIN"
    assert_text "Natagora" # organisation liée de Léa
    screenshot_responsive("contacto-tableau")

    # Switch → Organisations : navigation pleine page, UNE seule ligne.
    naviguer! "[data-testid=contacts-kind-organisation]"
    assert_selector "[data-testid=contacts-kind-organisation][aria-selected=true]"
    assert_selector "[data-testid=contact-row]", count: 1
    assert_text "Natagora"
    assert_no_text "Léa MARTIN"
    naviguer! "[data-testid=contacts-kind-person]"
    assert_selector "[data-testid=contact-row]", count: 2

    # Filtre Étiquette (auto-submit Turbo Frame) → la frame se stabilise à UNE ligne.
    select "bénévole", from: "tag_id"
    assert_selector "[data-testid=contact-row]", count: 1
    assert_no_text "Karim BENSALAH"
    # #1366 — LA FRAME N'A PAS FINI DE NAVIGUER QUAND ELLE TIENT SA LIGNE. Elle avance
    # l'historique (`turbo_action: advance`) : Turbo lance SA propre visite Drive vers
    # l'URL filtrée APRÈS le rendu, et cette visite annule toute navigation pleine page
    # partie entre les deux — c'est ce qui avalait le clic ci-dessous. Ni le contenu ni
    # l'URL ne disent la fin ; `complete` si (mesure dans `frame_a_fini_de_naviguer!`).
    frame_a_fini_de_naviguer!("contacts-results")
    # « Réinitialiser » = navigation pleine page (turbo_frame _top) : remet la barre ET
    # la frame à zéro → on attend le retour aux 2 lignes avant d'asserter.
    naviguer! "[data-testid=contacts-clear]"
    assert_selector "[data-testid=contact-row]", count: 2
    assert_text "Léa MARTIN"

    # Epic #355 P6 : le gate est l'ADHESION — la cellule PROMEUT en membre
    # adherent (une seule direction), plus un switch on/off (#696).
    within(find("[data-testid=contact-row]", text: "Léa MARTIN")) do
      accept_confirm { js_click "[data-testid=portal-access-toggle]" }
    end
    within(find("[data-testid=contact-row]", text: "Léa MARTIN")) do
      assert_selector "[data-testid=portal-access-member]", text: I18n.t("ui.contacts_member_on"), wait: ATTENTE_SERVEUR
    end
    # Le gate est l'ADHESION (#355) — plus le flag portal_enabled (#696).
    assert Member.find_by(email: @lea.email)&.asbl_member?, "la promotion cree l'adhesion ASBL"
    screenshot_responsive("contacto-tableau-acces-active")
  end

  test "a contact row opens the contact card (name link — works without JS)" do
    sign_in_as @admin
    visit contacto_contacts_path
    assert_selector "[data-testid=contact-row]", count: 2 # rendu stabilisé (personnes)
    # Le lien focusable du nom est l'affordance garantie de la ligne (progressive
    # enhancement) ; la rangée ENTIÈRE est cliquable via le contrôleur Stimulus partagé
    # `row-link` (déjà couvert ailleurs — Nurserio/Planto), qui ne fait que rediriger
    # vers cette même URL. On teste ici le chemin déterministe.
    js_click "[data-testid=contact-name-link]", text: "Karim BENSALAH"
    assert_selector "h1", text: "Karim BENSALAH"
  end

  private

  # Clique, puis attend la page servie par le serveur, pas l'aperçu tiré du
  # cache de Turbo : `turbo:load` ne part qu'après le VRAI rendu. Le drapeau
  # vit sur `window`, que les visites Turbo ne remplacent pas.
  def naviguer!(selecteur)
    page.execute_script(<<~JS)
      window.__tnCharge = false
      document.addEventListener("turbo:load", () => { window.__tnCharge = true }, { once: true })
    JS
    js_click selecteur
    assert_eventually(true) { page.evaluate_script("window.__tnCharge === true") }
  end
end
