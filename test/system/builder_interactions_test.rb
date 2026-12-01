require "application_system_test_case"

# ISC-1155 (#1183) — RÉAGIR ET TRIER, AU NAVIGATEUR.
#
# Ce que seul ce banc peut dire : que les gestes de B3 EXISTENT à l'écran et
# qu'ils s'enchaînent. Un test d'intégration prouve qu'un POST écrit la bonne
# ligne ; il ne prouve pas qu'un bouton est là, ni qu'un Turbo Stream repose le
# compteur sans recharger la page, ni qu'une modale s'ouvre.
#
# DEUX COMPTES, parce que la moitié des règles porte sur la frontière entre eux :
# un membre ordinaire vote, suit, trie et filtre ; un bâtisseur étiquette, note
# et fusionne. Un seul compte à qui l'on donnerait le grant en cours de route ne
# prouverait rien de cette frontière.
class BuilderInteractionsTest < ApplicationSystemTestCase
  setup do
    @projet = Project.builder
    @auteur = users(:one)
    @auteur.update!(first_name: "Camille", last_name: "Auteure")
    @membre = users(:two)
    @membre.update!(first_name: "Maëlle", last_name: "Brasseur")

    @batisseur = User.create!(email_address: "batisseur-systeme@example.com", password: "password",
                              first_name: "Bea", last_name: "Bâtisseuse")
    Membership.create!(user: @batisseur, hub: hubs(:wallonie), role: "member")
    InterfaceGrant.create!(user: @batisseur, interface: "builder", hub: nil)

    @calendrier = composer!("Le calendrier saute une semaine", kind: "bug",
                            corps: "Vu ce matin sur mobile : la semaine 34 manque.")
    @export = composer!("Pouvoir exporter les heures en CSV", kind: "need",
                        corps: "Pour la compta de fin de mois.")
    @doublon = composer!("Le calendrier oublie une semaine", kind: "bug",
                         corps: "Même chose que l'autre, en fait.")
  end

  # ── ISC-1147/1148/1149 — LE PARCOURS D'UN MEMBRE ───────────────────────────

  test "depuis un second compte : voter, retrouver la demande dans « Suivies », trier, filtrer, ouvrir" do
    sign_in_as @membre
    visit builder_requests_path
    assert_selector "[data-testid=builder-index]", wait: ATTENTE_SERVEUR

    # (a) VOTER DEPUIS LA LISTE. Le compteur se repose par Turbo Stream, sans
    #     recharger : c'est l'URL inchangée qui le prouve autant que le bouton.
    ligne = "[data-testid=builder-row][data-id='#{@calendrier.id}']"
    assert_selector "#{ligne} [data-testid=builder-vote][data-state=off]", wait: ATTENTE_SERVEUR
    js_click "#{ligne} [data-testid=builder-vote]"
    assert_selector "[data-testid=builder-vote][data-state=on][data-id='#{@calendrier.id}']", wait: ATTENTE_SERVEUR
    # ISC-1228 (#1239) — le mot ne bouge pas sous le clic, seule la coche arrive.
    assert_selector "[data-testid=builder-vote][data-state=on][data-id='#{@calendrier.id}']",
                    text: "Moi aussi ✓", wait: ATTENTE_SERVEUR
    assert_equal 1, @calendrier.recordable.reload.votes_count

    # (b) « SUIVIES » LA RETROUVE — parce que la voix a posé l'abonnement, sans
    #     que personne n'ait coché quoi que ce soit.
    visit builder_requests_path(following: 1)
    assert_selector "[data-testid=builder-row][data-id='#{@calendrier.id}']", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=builder-row][data-id='#{@export.id}']"

    # (c) CHANGER DE TRI : l'URL le porte, l'onglet actif le dit.
    visit builder_requests_path
    js_click "[data-testid=builder-sort-recent]"
    assert_selector "[data-testid=builder-sort-recent][aria-current=page]", wait: ATTENTE_SERVEUR

    # (d) FILTRER PAR TYPE, puis par étiquette — la barre s'applique toute seule.
    @calendrier.recordable.tag!("mobile", by: @batisseur)
    visit builder_requests_path(kind: "need")
    assert_selector "[data-testid=builder-row][data-id='#{@export.id}']", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=builder-row][data-id='#{@calendrier.id}']"
    assert_selector "[data-testid=builder-active-filter]", text: /Type/

    visit builder_requests_path(tag: "mobile")
    assert_selector "[data-testid=builder-row][data-id='#{@calendrier.id}']", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=builder-row][data-id='#{@export.id}']"

    # (e) OUVRIR LA FICHE : le bloc « Soutiens » dit combien de gens sont derrière.
    js_click "[data-testid=builder-row][data-id='#{@calendrier.id}'] [data-testid=builder-row-title]"
    assert_selector "[data-testid=builder-request]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=builder-support]"
    assert_selector "[data-testid=builder-vote-count]", text: /1 personne a aussi besoin de ça/
  end

  # ── ISC-1150/1151/1152 — LE PARCOURS D'UN BÂTISSEUR ────────────────────────

  test "depuis un compte bâtisseur : étiqueter, noter, fusionner, et lire le bandeau" do
    sign_in_as @batisseur
    visit builder_request_path(@calendrier)
    assert_selector "[data-testid=builder-request]", wait: ATTENTE_SERVEUR

    # (a) POSER UNE ÉTIQUETTE — Entrée envoie, la pastille arrive par Turbo.
    js_fill "names", "mobile"
    # Entrée envoie : le formulaire n'a qu'un champ, donc la soumission
    # implicite du navigateur s'applique. `js_submit` ne convient pas — il passe
    # l'élément en SUBMITTER à `requestSubmit`, et un champ texte n'en est pas un.
    page.execute_script("document.querySelector('[data-testid=builder-tag-input]').form.requestSubmit()")
    assert_selector "[data-testid=builder-tag]", text: "mobile", wait: ATTENTE_SERVEUR
    assert_equal [ "mobile" ], @calendrier.recordable.reload.tags.map(&:name)

    # (b) ÉCRIRE UNE NOTE INTERNE — le bloc n'existe que pour les bâtisseurs, et
    #     l'enregistrement part quand on quitte le champ.
    assert_selector "[data-testid=builder-notes]"
    editeur_branche!("[data-testid=builder-notes-editor]")
    coller_dans_lediteur!("[data-testid=builder-notes-editor] [contenteditable]",
                          "Doublon probable de l'autre demande calendrier.",
                          extrait: "Doublon probable")
    page.execute_script("document.querySelector('[data-testid=builder-notes] [contenteditable]').blur()")
    assert_selector "[data-testid=builder-notes-status]", text: /Enregistré/, wait: ATTENTE_SERVEUR
    assert_includes @calendrier.recordable.reload.builder_notes.to_s, "Doublon probable"

    # (c) FUSIONNER LA DOUBLON — la modale, la confirmation, le bandeau.
    visit builder_request_path(@doublon)
    js_click "[data-testid=builder-merge-open]"
    assert_selector "[data-testid=builder-merge-modal]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=builder-merge-warning]", text: /définitif/

    js_fill "url", builder_request_url(@calendrier)
    accept_confirm { js_submit "[data-testid=builder-merge-submit]" }

    assert_selector "[data-testid=builder-also-asked-row]", wait: ATTENTE_SERVEUR
    assert_equal "merged", @doublon.recordable.reload.status

    visit builder_request_path(@doublon)
    assert_selector "[data-testid=builder-merged-banner]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=builder-vote]"
  end

  # ── LES CAPTURES JOINTES À LA PR ────────────────────────────────────────────

  test "captures : liste filtrée, fiche avec Soutiens et Tags, modale de fusion, notes internes" do
    @calendrier.recordable.tag!("mobile", by: @batisseur)
    @calendrier.recordable.vote!(@membre)
    @calendrier.recordable.update!(builder_notes: "<div>Doublon probable de l'autre demande calendrier.</div>")

    dossier = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dossier)

    sign_in_as @batisseur
    page.driver.browser.manage.window.resize_to(*DESKTOP)

    visit builder_requests_path(tag: "mobile", sort: "top")
    assert_selector "[data-testid=builder-filters]", wait: ATTENTE_SERVEUR
    page.save_screenshot(dossier.join("builder-liste-desktop.png").to_s)

    visit builder_request_path(@calendrier)
    assert_selector "[data-testid=builder-support]", wait: ATTENTE_SERVEUR
    page.save_screenshot(dossier.join("builder-fiche-desktop.png").to_s)

    visit builder_request_path(@doublon)
    js_click "[data-testid=builder-merge-open]"
    assert_selector "[data-testid=builder-merge-modal]", wait: ATTENTE_SERVEUR
    page.save_screenshot(dossier.join("builder-fusion-desktop.png").to_s)

    # Le BANDEAU, sur une demande réellement fusionnée.
    @doublon.recordable.merge_into!(@calendrier.recordable, by: @batisseur)
    visit builder_request_path(@doublon)
    assert_selector "[data-testid=builder-merged-banner]", wait: ATTENTE_SERVEUR
    page.save_screenshot(dossier.join("builder-bandeau-desktop.png").to_s)

    # MOBILE — PAR ÉMULATION CDP, et VÉRIFIÉE. `resize_to(390, …)` ment : Chrome
    # headless refuse de descendre sous 500 px et recadre en silence, si bien
    # que le PNG sortirait à 500 px en se faisant passer pour du 390 (#1215).
    visit builder_requests_path(tag: "mobile")
    en_mobile do |largeur|
      assert_equal 390, largeur, "la capture mobile mentirait : l'émulation n'a pas pris"
      visit builder_requests_path(tag: "mobile")
      assert_selector "[data-testid=builder-filters]", wait: ATTENTE_SERVEUR
      page.save_screenshot(dossier.join("builder-liste-mobile.png").to_s)

      # ISC-1153 — UNE COLONNE, ET ON LE MESURE. Avant correction, la zone
      # d'actions prenait sa largeur naturelle et le titre tombait à « L… » :
      # aucune assertion de débordement ne l'aurait vu, puisque rien ne
      # dépassait — la ligne se pliait, en silence. On lit donc la largeur
      # RÉELLE du bloc titre.
      largeur_titre = page.evaluate_script(
        "document.querySelector('[data-testid=builder-row-title]').getBoundingClientRect().width"
      )
      assert_operator largeur_titre, :>=, 200,
                      "le titre ne fait que #{largeur_titre.round} px à 390 : la ligne s'est repliée en colonnes"

      visit builder_request_path(@calendrier)
      assert_selector "[data-testid=builder-support]", wait: ATTENTE_SERVEUR
      page.save_screenshot(dossier.join("builder-fiche-mobile.png").to_s)

      # Le bloc de notes internes, en vue bâtisseur, sur mobile.
      page.execute_script("document.querySelector('[data-testid=builder-notes]').scrollIntoView({ block: 'center' })")
      page.save_screenshot(dossier.join("builder-notes-mobile.png").to_s)

      debordement = page.evaluate_script(
        "Math.ceil(document.documentElement.scrollWidth) - Math.ceil(document.documentElement.clientWidth)"
      )
      assert_operator debordement, :<=, 1, "la fiche déborde de #{debordement} px à 390 px"
    end
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end

  private

  def composer!(titre, kind: "bug", corps: nil)
    recording = Recording.compose!(bucket: @projet, creator: @auteur,
                                   recordable: BuilderRequest.new(kind: kind), title: titre)
    recording.recordable.update!(body: "<div>#{corps || titre}</div>")
    recording
  end

  def editeur_branche!(selecteur)
    assert_selector "#{selecteur} [contenteditable][data-lexical-editor=true]",
                    visible: :all, wait: ATTENTE_SERVEUR
  end

  COLLER_JS = <<~JS.freeze
    (selecteur, texte) => {
      const zone = document.querySelector(selecteur)
      if (!zone) return false
      zone.focus()
      const dt = new DataTransfer()
      dt.setData("text/plain", texte)
      zone.dispatchEvent(new ClipboardEvent("paste", { clipboardData: dt, bubbles: true, cancelable: true }))
      return true
    }
  JS

  # Écrire par COLLAGE : la frappe clavier synthétique se perd dans un éditeur
  # Lexxy sous charge (#1073), le `paste` emprunte le chemin d'entrée de Lexical.
  def coller_dans_lediteur!(selecteur, texte, extrait: texte)
    rejouer_le_geste!("le collage dans #{selecteur}",
                      arrive: -> { has_selector?(selecteur, text: extrait, wait: 2) }) do
      page.evaluate_script("(#{COLLER_JS})(#{selecteur.to_json}, #{texte.to_json})")
    end
  end
end
