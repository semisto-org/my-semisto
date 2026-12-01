require "application_system_test_case"

# ISC-1165 (#1184) — LE SUIVI, AU NAVIGATEUR.
#
# Ce que seul ce banc peut dire : que le parcours S'ENCHAÎNE. Un test
# d'intégration prouve qu'un POST écrit le bon statut ; il ne prouve pas qu'un
# menu s'ouvre, qu'une modale se charge dans son frame, que la frise gagne un
# pas, ni que le badge de Nouveautés s'allume puis s'éteint.
#
# DEUX SESSIONS, SÉQUENTIELLES (jamais deux navigateurs en parallèle : le banc
# tourne à trois workers, et une seconde fenêtre triplerait la charge pour
# prouver la même chose). Un bâtisseur pousse la demande de Nouveau à Livré ;
# l'auteur se connecte ensuite, lit sa notification, la frise, et répond « Non,
# pas pour moi ».
class BuilderWorkflowTest < ApplicationSystemTestCase
  setup do
    @projet = Project.builder
    @auteur = users(:one)
    @auteur.update!(first_name: "Camille", last_name: "Auteure")
    @batisseur = User.create!(email_address: "batisseur-workflow@example.com", password: "password",
                              first_name: "Bea", last_name: "Bâtisseuse")
    Membership.create!(user: @batisseur, hub: hubs(:wallonie), role: "member")
    InterfaceGrant.create!(user: @batisseur, interface: "builder", hub: nil)

    @demande = composer!("Le calendrier saute une semaine",
                         corps: "Vu ce matin sur mobile : la semaine 34 manque.")
    @refusee = composer!("Tout mettre en violet", corps: "Ce serait plus joli.")
  end

  # ── LE PARCOURS DU BÂTISSEUR ───────────────────────────────────────────────

  test "un bâtisseur pousse la demande de Nouveau à Planifié, En cours, puis Livré" do
    sign_in_as @batisseur
    visit builder_request_path(@demande)
    assert_selector "[data-testid=builder-request]", wait: ATTENTE_SERVEUR

    # (a) PLANIFIÉ, avec un mot. Le menu n'offre que les trois sorties permises.
    ouvrir_le_menu_de_statut!
    # Capybara ne prend PAS de message positionnel (`SelectorQuery` refuse les
    # paramètres inutilisés) : le pourquoi vit en commentaire, pas en argument.
    # Le menu ne propose jamais ce que le modèle refuserait ensuite.
    assert_no_selector "[data-testid=builder-status-to-delivered]"
    js_click "[data-testid=builder-status-to-planned]"
    assert_selector "[data-testid=builder-status-modal][data-to=planned]", wait: ATTENTE_SERVEUR
    js_fill "note", "On s'en occupe dans les prochaines semaines."
    js_click "[data-testid=builder-status-submit]"

    assert_selector "[data-testid=builder-timeline-step][data-step=planned]", wait: ATTENTE_SERVEUR
    assert_equal "planned", @demande.recordable.reload.status
    # Le mot vit AUSSI dans le fil, signé : c'est le fil qui raconte la demande.
    assert_text "prochaines semaines"

    # (b) EN COURS, puis (c) LIVRÉ — même geste, sans mot pour l'un.
    passer_a!("in_progress")
    assert_equal "in_progress", @demande.recordable.reload.status

    passer_a!("delivered", note: "C'est en ligne : la semaine 34 revient.")
    assert_equal "delivered", @demande.recordable.reload.status

    # LA FRISE À TROIS PAS (plus le dépôt, qui est toujours le premier).
    assert_selector "[data-testid=builder-timeline-step]", count: 4, wait: ATTENTE_SERVEUR
  end

  test "un refus exige sa raison, et la fiche la porte ensuite en toutes lettres" do
    sign_in_as @batisseur
    visit builder_request_path(@refusee)
    assert_selector "[data-testid=builder-request]", wait: ATTENTE_SERVEUR

    ouvrir_le_menu_de_statut!
    js_click "[data-testid=builder-status-to-declined]"
    assert_selector "[data-testid=builder-status-modal][data-to=declined]", wait: ATTENTE_SERVEUR
    # Le compteur dit où l'on en est du minimum — sans lui, on découvre le seuil
    # en se faisant refuser.
    assert_selector "[data-testid=builder-status-counter]", text: "0 / 20"
    js_fill "reason", "Le violet ne passe pas le contraste minimum sur les pastilles."
    assert_selector "[data-testid=builder-status-counter]", text: %r{\A(?!0 / 20)}, wait: ATTENTE_SERVEUR
    js_click "[data-testid=builder-status-submit]"

    assert_selector "[data-testid=builder-declined-reason]", wait: ATTENTE_SERVEUR
    assert_text "contraste minimum"
    assert_no_selector "[data-testid=builder-vote]", text: "Moi aussi"
    assert_equal "declined", @refusee.recordable.reload.status
  end

  # ── LE PARCOURS DE L'AUTEUR ────────────────────────────────────────────────

  test "l'auteur lit sa notification, la frise, et répond « Non, pas pour moi »" do
    livrer!(@demande, note: "C'est en ligne : la semaine 34 revient.")

    sign_in_as @auteur
    visit notifications_path
    assert_selector "[data-testid=notif-item]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=notif-builder-status]", text: /Livré/
    assert_selector "[data-testid=notif-builder-ask]"

    visit builder_request_path(@demande)
    assert_selector "[data-testid=builder-timeline-step][data-step=delivered]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=builder-resolution]"

    js_fill "comment", "Ça marche sur desktop, pas sur mobile."
    js_click "[data-testid=builder-resolution-no]"

    assert_selector "[data-testid=builder-timeline-step][data-step=considering]", wait: ATTENTE_SERVEUR
    assert_equal "considering", @demande.recordable.reload.status
    assert_text "pas sur mobile"
    # La demande n'est plus livrée : il n'y a plus rien à confirmer.
    assert_no_selector "[data-testid=builder-resolution]"
  end

  # ── LES VUES DE LECTURE ────────────────────────────────────────────────────

  test "feuille de route et Nouveautés suivent chaque pas ; le badge s'allume puis s'éteint" do
    sign_in_as @auteur

    # (a) PLANIFIÉ → la demande entre dans la colonne « Planifié ».
    @demande.recordable.transition!(to: "planned", by: @batisseur)
    visit builder_roadmap_path
    assert_selector "[data-testid=builder-roadmap-column][data-status=planned] [data-id='#{@demande.id}']",
                    wait: ATTENTE_SERVEUR

    # (b) EN COURS → elle change de colonne.
    @demande.recordable.transition!(to: "in_progress", by: @batisseur)
    visit builder_roadmap_path
    assert_selector "[data-testid=builder-roadmap-column][data-status=in_progress] [data-id='#{@demande.id}']",
                    wait: ATTENTE_SERVEUR

    # (c) LIVRÉ → colonne « Livré », ET le badge s'allume dans le sélecteur d'apps.
    @demande.recordable.transition!(to: "delivered", by: @batisseur, note: "C'est en ligne.")
    visit builder_roadmap_path
    assert_selector "[data-testid=builder-roadmap-column][data-status=delivered] [data-id='#{@demande.id}']",
                    wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=builder-nav-news-badge]", text: "1"

    # (d) LES NOUVEAUTÉS la racontent, avec le mot de livraison — et la visite
    #     éteint le point.
    visit builder_news_path
    assert_selector "[data-testid=builder-news-entry][data-id='#{@demande.id}']", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=builder-news-note]", text: /en ligne/
    visit builder_roadmap_path
    assert_no_selector "[data-testid=builder-nav-news-badge]"
  end

  # ── LES CAPTURES JOINTES À LA PR ────────────────────────────────────────────

  test "captures : fiche et frise, modale de refus, Hey !, feuille de route, Nouveautés, résolution, tableau de bord" do
    livrer!(@demande, note: "C'est en ligne : la semaine 34 revient.")
    @refusee.recordable.transition!(to: "declined", by: @batisseur,
                                    reason: "Le violet ne passe pas le contraste minimum sur les pastilles.")

    sign_in_as @batisseur

    # (1) LA FICHE, avec sa frise à trois pas et son menu de statut OUVERT.
    visit builder_request_path(@demande)
    assert_selector "[data-testid=builder-timeline-step][data-step=delivered]", wait: ATTENTE_SERVEUR
    ouvrir_le_menu_de_statut!
    screenshot_responsive("builder-suivi-fiche")

    # (2) LA MODALE DE REFUS, champ et compteur visibles.
    visit builder_request_path(composer!("Une demande à refuser"))
    assert_selector "[data-testid=builder-request]", wait: ATTENTE_SERVEUR
    ouvrir_le_menu_de_statut!
    js_click "[data-testid=builder-status-to-declined]"
    assert_selector "[data-testid=builder-status-reason]", wait: ATTENTE_SERVEUR
    screenshot_responsive("builder-suivi-refus")

    # (3) LA FEUILLE DE ROUTE et (4) LES NOUVEAUTÉS.
    visit builder_roadmap_path
    assert_selector "[data-testid=builder-roadmap-column]", minimum: 3, wait: ATTENTE_SERVEUR
    screenshot_responsive("builder-suivi-roadmap")

    visit builder_news_path
    assert_selector "[data-testid=builder-news-entry]", wait: ATTENTE_SERVEUR
    screenshot_responsive("builder-suivi-nouveautes")

    # (5) LE TABLEAU DE BORD (bâtisseurs seulement).
    visit builder_dashboard_path
    assert_selector "[data-testid=builder-dashboard-statuses]", wait: ATTENTE_SERVEUR
    screenshot_responsive("builder-suivi-tableau")

    # (6) LA NOTIFICATION DANS « HEY ! » et (7) LE PANNEAU DE RÉSOLUTION —
    #     tous deux du point de vue de L'AUTEUR, qui est le seul à les voir.
    sign_in_as @auteur
    visit notifications_path
    assert_selector "[data-testid=notif-builder-status]", wait: ATTENTE_SERVEUR
    screenshot_responsive("builder-suivi-notification")

    visit builder_request_path(@demande)
    assert_selector "[data-testid=builder-resolution]", wait: ATTENTE_SERVEUR
    page.execute_script("document.querySelector('[data-testid=builder-resolution]').scrollIntoView({ block: 'center' })")
    screenshot_responsive("builder-suivi-resolution")

    # MOBILE — la mise en page est jugée à 390 px CSS, et on le VÉRIFIE :
    # `resize_to` ment sous 500 px (#1215), d'où l'émulation CDP et l'assertion
    # sur `window.innerWidth`. Les colonnes de la feuille de route doivent alors
    # s'empiler, « En cours » en premier.
    en_mobile do |largeur|
      assert_equal 390, largeur, "la mesure mobile mentirait : l'émulation n'a pas pris"
      visit builder_roadmap_path
      assert_selector "[data-testid=builder-roadmap-column]", minimum: 3, wait: ATTENTE_SERVEUR

      hauts = page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll("[data-testid=builder-roadmap-column]"))
             .map((c) => [c.dataset.status, Math.round(c.getBoundingClientRect().top)])
      JS
      ordonnees = hauts.sort_by(&:last).map(&:first)
      assert_equal "in_progress", ordonnees.first,
        "à 390 px les colonnes s'empilent, et « En cours » arrive en premier — ordre visuel : #{ordonnees.inspect}"

      debordement = page.evaluate_script(
        "Math.ceil(document.documentElement.scrollWidth) - Math.ceil(document.documentElement.clientWidth)"
      )
      assert_operator debordement, :<=, 1, "la feuille de route déborde de #{debordement} px à 390 px"
    end
  end

  private

  def composer!(titre, corps: nil)
    recording = Recording.compose!(bucket: @projet, creator: @auteur,
                                   recordable: BuilderRequest.new(kind: "bug"), title: titre)
    recording.recordable.update!(body: "<div>#{corps || titre}</div>")
    recording
  end

  # Le menu « Statut » vit derrière un ••• à libellé dans la barre permanente.
  def ouvrir_le_menu_de_statut!
    js_click "[data-testid=builder-status-menu] [data-testid=overflow-trigger]"
    assert_selector "[data-testid=builder-status-menu] [data-testid=overflow-panel]", wait: ATTENTE_SERVEUR
  end

  def passer_a!(cible, note: nil)
    ouvrir_le_menu_de_statut!
    js_click "[data-testid=builder-status-to-#{cible}]"
    assert_selector "[data-testid=builder-status-modal][data-to=#{cible}]", wait: ATTENTE_SERVEUR
    js_fill("note", note) if note
    js_click "[data-testid=builder-status-submit]"
    assert_selector "[data-testid=builder-timeline-step][data-step=#{cible}]", wait: ATTENTE_SERVEUR
  end

  # Le chemin complet, posé au MODÈLE : ce banc-ci mesure ce qui s'affiche, pas
  # une seconde fois ce que le banc de modèle prouve déjà.
  def livrer!(recording, note: nil)
    recording.recordable.transition!(to: "planned", by: @batisseur)
    recording.recordable.transition!(to: "in_progress", by: @batisseur)
    recording.recordable.transition!(to: "delivered", by: @batisseur, note: note)
  end
end
