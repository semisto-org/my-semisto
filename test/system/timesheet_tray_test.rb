require "application_system_test_case"

# #770 — le panneau de pointage AU NAVIGATEUR. Ce que l'intégration ne peut pas
# prouver : que le panneau reste OUVERT après une saisie (c'est tout le point de
# l'issue — pointer sans quitter ce qu'on fait), qu'Échap le referme, et qu'ouvrir
# un autre panneau le referme.
class TimesheetTraySystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle",
                               creator: @user, time_tracking_enabled: true)
    @project.project_memberships.find_or_create_by!(user: @user)
  end

  test "on pointe depuis la barre sans quitter la page, et le panneau reste ouvert" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    chemin_avant = current_path

    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR
    # #883 — le panneau ne porte PLUS de liste des dernières lignes : il n'a
    # que son formulaire. Rien à assert sur un « état vide » qui n'existe plus.

    choisir_le_projet_du_tiroir! "Verger de Yvoir"
    js_fill "timesheet[hours]", "2"
    js_submit "[data-testid=tray-timesheet-submit]"

    # #883 — la preuve d'enregistrement a changé de FORME, pas de nature : le
    # panneau confirme par un message (`role="status"` — une réussite s'annonce
    # sans interrompre) au lieu d'insérer une ligne dans une liste qu'on a
    # retirée. On assert donc la confirmation ET la ligne EN BASE, ce qui est
    # plus fort que la présence d'un `<li>`.
    assert_selector "[data-testid=tray-timesheet-saved]", wait: ATTENTE_SERVEUR
    assert_equal 2.0, Timesheet.where(user: @user).order(:created_at).last.hours.to_f
    # …le panneau est TOUJOURS ouvert…
    assert_selector "[data-testid=tray-panel-timesheets]"
    # …et la page n'a pas bougé. C'est l'issue entière, en une assertion.
    assert_equal chemin_avant, current_path

    # Le formulaire est prêt pour une seconde saisie : date à aujourd'hui, heures
    # vides. #1094 — la remise à zéro suit la réponse Turbo, elle n'est pas dans
    # le même tour de boucle que la confirmation : on ré-interroge au lieu de
    # lire le DOM une fois.
    assert_eventually(Date.current.to_s) { find("[data-testid=tray-timesheet-date]").value }
    assert_eventually("") { find("[data-testid=tray-timesheet-hours]").value }

    assert_equal 1, Timesheet.where(user: @user).count
    screenshot_responsive("770-tray-timesheet-ligne-ajoutee")
  end

  # Le segmented control est un contrôle CUSTOM : le radio est `sr-only` et c'est
  # le label qui porte l'apparence. Donc ce que fait un vrai doigt — cliquer le
  # libellé — doit bel et bien cocher le radio, et le teinter. Sans ce banc, on
  # aurait un joli bouton qui n'enregistre rien.
  test "cliquer « Semos » coche vraiment le Semos, et se voit NETTEMENT" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR

    # Au départ : Semos (Michael, 2026-10-28). #1094 — par `assert_selector`,
    # qui ré-interroge : `find(…).checked?` lit une fois, et le panneau arrive
    # par une Turbo Frame chargée à l'ouverture. On passe d'abord à
    # « Facturable » pour que le clic sur « Semos » soit un vrai changement.
    assert_selector "[data-testid=tray-timesheet-volunteer]:checked", visible: :all
    js_click "label:has([data-testid=tray-timesheet-billable])"
    assert_selector "[data-testid=tray-timesheet-billable]:checked", visible: :all

    # `js_click` et non `choose(allow_label_click:)` : un clic synthétique headless
    # se perd par intermittence (défaut mesuré de ce projet, cf. la note de
    # `js_click`). Le geste testé reste le même — cliquer le LIBELLÉ, puisque le
    # radio est `sr-only` — mais il arrive à tous les coups.
    js_click "label:has([data-testid=tray-timesheet-volunteer])"
    assert_selector "[data-testid=tray-timesheet-volunteer]:checked", visible: :all
    assert_no_selector "[data-testid=tray-timesheet-billable]:checked", visible: :all
    # Et le segment actif passe en PLEIN : `.tn-seg:has(input:checked)`, posé hors
    # `@layer` — dedans, les utilitaires l'auraient écrasé sans un mot.
    #
    # Le fond était `brand-50` jusqu'au 2026-08-21 ; Michael ne voyait pas ce qui
    # était sélectionné. Une teinte à 3 % d'écart avec le blanc convient à une
    # bascule de confort, pas au contrôle qui décide si des heures sont facturées.
    #
    # ISC-899 (2026-09-02) — le plein CHANGE DE TEINTE, pas de force. Il était
    # `brand-600`, exactement la couleur du bouton d'enregistrement posé dessous
    # (mesuré : `rgb(91, 87, 129)` des deux côtés) ; il passe à l'encre
    # `loam-900`, et le bouton garde seul l'aplat de marque. Ce que ce banc-ci
    # garde reste le même : que le retenu soit un RENVERSEMENT, pas une nuance.
    segment = find("[data-testid=tray-timesheet-volunteer]", visible: false).find(:xpath, "..")
    # `css_value` ne réessaie PAS, contrairement aux matchers Capybara — et la
    # classe `transition` anime le fond sur 150 ms.
    #
    # #1094 — CE BANC ROUGISSAIT ICI, et le helper qu'il portait en était la
    # cause. `teinte_posee` rendait DEUX LECTURES IDENTIQUES comme preuve
    # d'arrivée, avec un budget de 2 s en dur. Mais l'état de DÉPART est stable
    # lui aussi : deux lectures prises avant le recalcul de style sont
    # identiques, et le helper rendait alors la teinte d'avant le clic. Relevé
    # le 2026-09-06, charge 107 : « Expected: [27, 23, 18] Actual: [0, 0, 0] » —
    # soit `rgba(0, 0, 0, 0)`, le fond TRANSPARENT du segment non retenu.
    #
    # `couleur_posee!` (partagé) attend l'ARRIVÉE de la couleur attendue, borné
    # par le seuil de la maison, et dit ce qu'il a lu quand elle ne vient pas.
    # Oracle positif : une régression de style rougit toujours.
    couleur_posee!(segment, attendue: [ 27, 23, 18, 1.0 ])
    # Comparé par VALEUR : Chrome rend tantôt `rgb(...)`, tantôt `rgba(..., 1)`.
    assert_equal [ 255, 255, 255, 1.0 ], lire_couleur(segment.native.css_value("color")),
                 "texte blanc sur le plein — c'est le renversement qui le rend lisible"
    # Le voisin, lui, n'est PAS peint : il laisse voir la gouttière `loam-100` de
    # la barre, et c'est elle qui fait lire le contrôle comme un choix.
    voisin = find("[data-testid=tray-timesheet-billable]", visible: false).find(:xpath, "..")
    assert_equal [ 0, 0, 0, 0.0 ], lire_couleur(voisin.native.css_value("background-color"))
    screenshot_responsive("timesheet-segment-semos")

    choisir_le_projet_du_tiroir! "Verger de Yvoir"
    js_fill "timesheet[hours]", "3"
    js_submit "[data-testid=tray-timesheet-submit]"
    assert_selector "[data-testid=tray-timesheet-saved]", wait: ATTENTE_SERVEUR # #883 — la confirmation, plus la liste

    assert_not Timesheet.where(user: @user).order(:created_at).last.billable?,
               "le clic sur le libellé doit produire une ligne SEMOS (billable=false)"
  end

  test "Échap referme le panneau, et ouvrir un autre le referme aussi" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR

    # #1094 — LA TOUCHE ÉTAIT PERDUE, et le banc accusait `closeOnEsc`. Relevé
    # le 2026-09-06, charge 107 : « expected not to find visible css
    # [tray-timesheet-form], found 1 match » — le panneau n'avait jamais reçu
    # Échap. On rejoue la VRAIE touche (pas un `KeyboardEvent` fabriqué, qui
    # passerait même si plus personne n'écoutait le clavier) jusqu'à ce que sa
    # conséquence soit là.
    frapper_touche!("body", :escape) { has_no_selector?("[data-testid=tray-timesheet-form]") }

    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR
    # Deux panneaux superposés se recouvrent : le tray ouvert ferme les autres
    # (mécanique partagée de `tray_controller`). Depuis le 2026-10-28, le
    # pointage est une modale qui couvre la barre — l'autre panneau s'ouvre
    # donc comme le ferait un raccourci clavier, par son `<details>`.
    page.execute_script("document.querySelector('[data-testid=tray-events]').open = true")
    assert_no_selector "[data-testid=tray-timesheet-form]"
    assert_no_selector "[data-testid=tray-panel-timesheets]:modal"
  end

  # 2026-10-28 — la modale centrée se referme par son bouton « Fermer » et par
  # un clic sur le fond, et le `<details>` suit : sans ça, le clic suivant sur
  # « Timesheet + » REFERMERAIT un panneau déjà invisible au lieu de le rouvrir.
  test "la modale se referme par « Fermer » et par le fond, et se rouvre au clic suivant" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-panel-timesheets]:modal [data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR

    js_click "[data-testid=tray-close]"
    assert_no_selector "[data-testid=tray-timesheet-form]"
    assert_no_selector "[data-testid=tray-timesheets][open]"

    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR

    # Le fond : un clic dont la cible est le `<dialog>` lui-même.
    page.execute_script("document.querySelector('[data-testid=tray-panel-timesheets]').dispatchEvent(new MouseEvent('click', { bubbles: true }))")
    assert_no_selector "[data-testid=tray-timesheet-form]"
    assert_no_selector "[data-testid=tray-timesheets][open]"
  end

  # ── Le sélecteur de projet avec recherche (demande Michael, 2026-08-21) ─────

  test "le sélecteur cherche un projet, groupes compris, et le retient" do
    %w[Abeille Zèbre].each do |nom|
      p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @user, time_tracking_enabled: true)
      p.project_memberships.find_or_create_by!(user: @user)
    end
    formation = Project.create!(hub: @hub, name: "Cursus 2026", kind: "academy",
                                creator: @user, time_tracking_enabled: true)
    formation.project_memberships.find_or_create_by!(user: @user)

    sign_in_as @user
    visit root_path(ancienne: 1)
    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR

    # Le JS a pris la main : le bouton paraît (il est `hidden` sans JS).
    js_click "[data-testid=tray-timesheet-project-button]"
    assert_selector "[data-testid=tray-timesheet-project-search]"

    # Les en-têtes de groupe sont là — lus DANS le select, pas re-rendus. Sans
    # tenir compte de la casse : le CSS les rend en capitales, et ce banc porte
    # sur la PRÉSENCE du groupe, pas sur la façon dont on le typographie.
    within "[data-testid=tray-timesheet-project-list]" do
      assert_text(/#{I18n.t("enums.project_kind.academy")}/i)
      assert_text(/#{I18n.t("enums.project_kind.circle")}/i)
    end

    # On tape : la liste se réduit, et l'en-tête du groupe vidé s'en va avec lui —
    # un titre de section sans section est un mensonge.
    js_fill "project_q", "curs"
    # Cadré sur la LISTE : « Abeille » figure aussi sur les cartes d'accueil et
    # sur le bouton du sélecteur, qui portent leur propre vérité.
    within "[data-testid=tray-timesheet-project-list]" do
      assert_text "Cursus 2026"
      assert_no_text "Abeille"
      assert_no_text(/#{I18n.t("enums.project_kind.circle")}/i)
    end

    js_click "[data-testid=tray-timesheet-project-picker] [data-value]:not([hidden])"
    assert_selector "[data-testid=tray-timesheet-project-button]", text: "Cursus 2026"
    # Le `<select>` — ce que le formulaire soumet — porte bien le nouveau choix.
    assert_equal formation.id.to_s, find("[data-testid=tray-timesheet-project]", visible: :all).value

    # Et la ligne pointée atterrit sur CE projet : le sélecteur n'est pas décoratif.
    js_fill "timesheet[hours]", "3"
    js_submit "[data-testid=tray-timesheet-submit]"
    assert_selector "[data-testid=tray-timesheet-saved]", wait: ATTENTE_SERVEUR # #883
    assert_equal 3.0, Timesheet.where(user: @user).order(:created_at).last.hours.to_f
    assert_equal formation.id, Timesheet.where(user: @user).order(:created_at).last.recording.bucket_id
  end

  # Pas de projet présélectionné (Michael, 2026-09-06, après la démo du Semisto
  # Day) : le tiroir posait le PREMIER projet de la liste comme choix par défaut,
  # et des heures partaient sur un projet que personne n'avait choisi. Ce banc
  # prouve les trois faces du geste AVEC JavaScript : l'invite s'affiche, en
  # registre atténué ; elle n'est pas une ligne de la liste ; et envoyer sans
  # choisir est REFUSÉ par le serveur, avec un message et la saisie intacte —
  # le `required` natif ne protège rien quand c'est un bouton qu'on clique.
  test "le tiroir ne présélectionne aucun projet, et refuse de pointer sans en choisir un" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR

    invite = I18n.t("ui.tray_timesheet_projet_choisir")
    assert_selector "[data-testid=tray-timesheet-project-button]", text: invite
    assert_equal "", find("[data-testid=tray-timesheet-project]", visible: :all).value
    # La contrainte native est partie avec le select rangé — sinon l'envoi
    # ci-dessous serait bloqué sans un mot, et ce banc n'aurait rien à mesurer.
    assert_equal false, page.evaluate_script("document.querySelector('[data-testid=tray-timesheet-project]').required")
    assert_equal "true", find("[data-testid=tray-timesheet-project-button]")["aria-required"]

    couleur_du_libelle = -> {
      page.evaluate_script("getComputedStyle(document.querySelector('[data-testid=tray-timesheet-project-button] [data-select-search-target=label]')).color")
    }
    attenue = couleur_du_libelle.call

    # L'invite n'est PAS une ligne de la liste : « Choisir un projet… » ne se choisit pas.
    js_click "[data-testid=tray-timesheet-project-button]"
    assert_selector "[data-testid=tray-timesheet-project-search]"
    within "[data-testid=tray-timesheet-project-list]" do
      assert_text "Verger de Yvoir"
      assert_no_text invite
    end
    assert_empty all("[data-testid=tray-timesheet-project-list] [data-value='']", visible: :all)
    js_click "[data-testid=tray-timesheet-project-button]" # referme, sans choisir

    # Envoyer sans choisir : refusé, DIT, rien d'écrit, saisie gardée.
    js_fill "timesheet[hours]", "2"
    js_fill "timesheet[kilometers]", "7"
    js_submit "[data-testid=tray-timesheet-submit]"
    assert_selector "[data-testid=tray-timesheet-error]", wait: ATTENTE_SERVEUR,
                    text: I18n.t("flash.timesheets.projet_manquant")
    assert_no_selector "[data-testid=tray-timesheet-saved]", visible: :all
    assert_equal 0, Timesheet.where(user: @user).count
    assert_equal 2.0, find("[data-testid=tray-timesheet-hours]").value.to_f
    assert_equal "7", find("[data-testid=tray-timesheet-km]").value
    assert_selector "[data-testid=tray-timesheet-project-button]", text: invite

    # On choisit : le libellé quitte le registre atténué, et l'envoi passe.
    choisir_le_projet_du_tiroir! "Verger de Yvoir"
    assert_not_equal attenue, couleur_du_libelle.call,
      "le libellé du bouton garde la couleur de l'invite après un vrai choix"
    js_fill "timesheet[hours]", "2"
    js_submit "[data-testid=tray-timesheet-submit]"
    assert_selector "[data-testid=tray-timesheet-saved]", wait: ATTENTE_SERVEUR
    assert_equal @project.id, Timesheet.where(user: @user).sole.recording.bucket_id
    # …et le formulaire repart sur l'invite : pas de projet posé pour la ligne suivante.
    assert_selector "[data-testid=tray-timesheet-project-button]", text: invite
  end

  test "une recherche sans résultat le dit, au lieu d'une liste vide" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR
    js_click "[data-testid=tray-timesheet-project-button]"
    js_fill "project_q", "zzzz-rien"
    assert_selector "[data-testid=tray-timesheet-project-empty]"
    screenshot_responsive("timesheet-selecteur-projet")
  end

  # ISC-1236 (#1242) — LA VISIBILITÉ SE MESURE, elle ne se relit pas dans le JS.
  # Capybara interroge le rendu : une case `hidden` n'est pas `visible?`, et
  # c'est exactement ce que voit la personne devant l'écran.
  test "la case « hors forfait » ne se montre que sous Facturable, et se décoche au Semos" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR

    # Au départ : « Semos » est retenu (2026-10-28), donc la case est absente.
    assert_selector "[data-testid=tray-timesheet-volunteer]:checked", visible: :all
    assert_no_selector "[data-testid=tray-timesheet-beyond-row]"

    # « Facturable » la fait paraître — décochée.
    basculer!("[data-testid=tray-timesheet-billable]")
    assert_selector "[data-testid=tray-timesheet-beyond-row]", visible: true
    assert_not find("[data-testid=tray-timesheet-beyond]", visible: :all).checked?

    # On la coche, puis on bascule au Semos : elle disparaît ET se décoche.
    cocher!("[data-testid=tray-timesheet-beyond]")
    screenshot_responsive("1242-tiroir-hors-forfait")

    basculer!("[data-testid=tray-timesheet-volunteer]")
    assert_no_selector "[data-testid=tray-timesheet-beyond-row]"
    assert_not find("[data-testid=tray-timesheet-beyond]", visible: :all).checked?,
               "une case masquée mais cochée serait un piège — et le serveur la refuserait"

    # Retour à « Facturable » : elle revient, décochée (on ne restaure pas un
    # choix que l'utilisateur vient d'abandonner).
    basculer!("[data-testid=tray-timesheet-billable]")
    assert_selector "[data-testid=tray-timesheet-beyond-row]", visible: true
    assert_not find("[data-testid=tray-timesheet-beyond]", visible: :all).checked?
  end

  test "la case cochée produit bien une ligne hors forfait" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR

    choisir_le_projet_du_tiroir! "Verger de Yvoir"
    js_fill "timesheet[hours]", "2"
    basculer!("[data-testid=tray-timesheet-billable]")
    cocher!("[data-testid=tray-timesheet-beyond]")
    js_submit "[data-testid=tray-timesheet-submit]"

    assert_selector "[data-testid=tray-timesheet-saved]", wait: ATTENTE_SERVEUR
    ligne = Timesheet.where(user: @user).order(:created_at).last
    assert ligne.beyond_package?
    assert ligne.billable?
  end

  private

  # Même parade que le segment (`js_click` sur un `sr-only` se perd en headless) :
  # on pose l'état et on dispatche le `change` que le contrôleur écoute, puis on
  # ATTESTE. Ce qui est mesuré ensuite, c'est la conséquence — la visibilité.
  # #1350 — capture, script et relecture dans la MÊME reprise partagée : le tiroir
  # se re-rend à chaque `change`, donc le nœud peut mourir entre la capture et le
  # geste. Poser `checked = true` est idempotent — un rejeu ne coche rien deux fois.
  def cocher!(selecteur)
    sur_le_noeud_vivant!("cocher #{selecteur}") do
      el = find(selecteur, visible: :all)
      page.execute_script(
        "arguments[0].checked = true; arguments[0].dispatchEvent(new Event('change', {bubbles: true}))", el
      )
      assert el.checked?, "#{selecteur} n'est pas cochée après le geste"
    end
  end

  # #1350 — même enveloppe que `cocher!`, pour la même raison.
  def basculer!(selecteur_radio)
    sur_le_noeud_vivant!("basculer #{selecteur_radio}") do
      el = find(selecteur_radio, visible: :all)
      page.execute_script(
        "arguments[0].checked = true; arguments[0].dispatchEvent(new Event('change', {bubbles: true}))", el
      )
      assert el.checked?, "#{selecteur_radio} n'est pas retenu après la bascule"
    end
  end
end
