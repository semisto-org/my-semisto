require "application_system_test_case"

# #1273 (ISC-1337, ISC-1344) — CE QUE L'INTÉGRATION NE PEUT PAS PROUVER.
#
# Un `assert_select` dit qu'une pastille est dans le DOM ; il ne dit pas qu'elle
# SE VOIT, ni que l'événement d'un chantier rangé se lit différemment de celui
# d'un chantier en cours. Ce banc mesure donc le rendu CALCULÉ — l'opacité de la
# puce, du bandeau et de la ligne d'agenda — et exige qu'il diffère. Un marquage
# qui ne changerait rien à l'écran ne marquerait rien, et aucune assertion de DOM
# ne le dirait. Pas de capture relue à l'œil comme preuve.
class CalendarArchivedProjectsSystemTest < ApplicationSystemTestCase
  setup do
    @patron = users(:one)
    @hub    = hubs(:wallonie)
    # Le hub courant se choisit par la SESSION, et un banc système n'a pas de
    # `switch_hub` avant la première page : on borne donc le compte à un seul hub,
    # comme le fait `calendar_hub_scope_test`. Sans ça, `current_hub` peut tomber
    # sur l'autre hub des fixtures et l'écran serait vide pour la bonne raison.
    @patron.memberships.where.not(hub_id: @hub.id).delete_all

    @actif   = projet("Pepiniere ecole")
    @archive = projet("Plantation Beauvechain")

    # Le 10 et le 12 du mois COURANT : deux jours qui tombent toujours dans la
    # grille demandée, quel que soit le mois où le banc tourne.
    @jour  = Date.current.beginning_of_month + 9
    @debut = Date.current.beginning_of_month + 11

    evenement(@actif,   "Bouturage de printemps", @jour.to_time.change(hour: 9, min: 30))
    evenement(@archive, "Chantier de plantation", @jour.to_time.change(hour: 14))
    # Le multi-jours : c'est lui qui devient un bandeau de semaine.
    evenement(@archive, "Semaine de chantier", @debut.to_time,
              fin: (@debut + 2).to_time, all_day: true)
    # ISC-1344 — annulé ET dans un projet archivé : les deux marqueurs, ensemble.
    annule = evenement(@archive, "Reunion annulee", @jour.to_time.change(hour: 16))
    annule.recordable.update!(cancelled_at: Time.current, cancelled_by: @patron)

    @archive.archive!
  end

  def projet(nom)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", access: "all_access", creator: @patron)
    p.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron)
    p
  end

  def evenement(projet, titre, debut, fin: nil, all_day: false)
    Recording.compose!(bucket: projet, creator: @patron,
                       parent: projet.tools.find_by(kind: "schedule").root_recording,
                       recordable: ScheduleEntry.new(starts_at: debut, ends_at: fin || (debut + 1.hour),
                                                     all_day: all_day),
                       title: titre)
  end

  # La pastille est rendue en `uppercase` par le CSS et Capybara lit le texte
  # PEINT : « ARCHIVÉ », pas « Archivé ». On compare donc sans la casse, plutôt
  # que de recopier la casse d'affichage dans l'assertion.
  PASTILLE_ARCHIVE = /archiv/i

  # Le clic DOM plutôt que le clic natif : sur cette barre d'outils, Selenium ne
  # dispatche rien (mesuré sur `calendar_hub_scope_test`, 2026-09-12). On exerce
  # le vrai élément et son vrai écouteur Stimulus, seule la souris est
  # court-circuitée.
  # #1350 — C'EST `js_click`, mot pour mot : même `find`, même `.click()` scripté.
  # La copie locale n'avait ni la reprise sur nœud périmé (#1344) ni le garde de
  # hit-testing (#1073) ; l'appel du socle a les deux.
  def cliquer(selecteur, **filtres)
    js_click(selecteur, wait: ATTENTE_SERVEUR, **filtres)
  end

  def opacite(selecteur)
    page.evaluate_script(<<~JS).to_f
      getComputedStyle(document.querySelector(#{selecteur.to_json})).opacity
    JS
  end

  test "ISC-1337 la puce, le bandeau et la ligne d'agenda d'un projet archivé se voient atténués et marqués" do
    sign_in_as @patron
    visit calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)

    # ── LA PUCE ───────────────────────────────────────────────────────────────
    # `title*=` et non `title=` depuis ISC-1409 (#1331) : l'infobulle de la puce
    # dit désormais « Projet · HH:MM · Titre ». On y cherche le titre au lieu de
    # l'y exiger seul.
    assert_selector "[data-testid=cal-event][title*='Chantier de plantation']", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=cal-event][title*='Chantier de plantation'] [data-testid=cal-event-archived]",
                    text: PASTILLE_ARCHIVE, wait: ATTENTE_SERVEUR
    # La puce d'un chantier EN COURS ne porte aucune pastille d'archive.
    assert_no_selector "[data-testid=cal-event][title*='Bouturage de printemps'] [data-testid=cal-event-archived]"

    rangee = opacite("[data-testid=cal-event][title*='Chantier de plantation']")
    active = opacite("[data-testid=cal-event][title*='Bouturage de printemps']")
    assert rangee < active,
      "la puce du chantier rangé est ATTÉNUÉE (#{rangee}) par rapport à celle du chantier en cours (#{active})"

    # ── LE BANDEAU ────────────────────────────────────────────────────────────
    assert_selector "[data-testid=cal-event-span][title='Semaine de chantier'] [data-testid=cal-event-archived]",
                    text: PASTILLE_ARCHIVE, wait: ATTENTE_SERVEUR
    # Sur le bandeau, la preuve du RENDU est la pastille et non l'opacité : sur le
    # calendrier du hub, un bandeau qui ne me concerne pas est DÉJÀ à `opacity-60`
    # (ISC-1078), et une mesure qui ne distingue pas ne prouve rien.

    # ── ISC-1344 — LES DEUX MARQUEURS, SUR LE MÊME OBJET ──────────────────────
    puce_annulee = find("[data-testid=cal-event][title*='Reunion annulee']", wait: ATTENTE_SERVEUR)
    assert puce_annulee.find("[data-testid=cal-event-archived]", wait: ATTENTE_SERVEUR),
      "la pastille « Archivé » tient malgré l'annulation"
    assert puce_annulee.find("[data-testid=cal-event-cancelled]", wait: ATTENTE_SERVEUR),
      "la pastille « Annulé » tient malgré l'archivage — aucune n'efface l'autre"

    # ── LA LIGNE D'AGENDA ─────────────────────────────────────────────────────
    visit calendar_path(view: "agenda", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=agenda-event][title='Chantier de plantation'] [data-testid=cal-event-archived]",
                    text: PASTILLE_ARCHIVE, wait: ATTENTE_SERVEUR
    ligne_rangee = opacite("[data-testid=agenda-event][title='Chantier de plantation']")
    ligne_active = opacite("[data-testid=agenda-event][title='Bouturage de printemps']")
    assert ligne_rangee < ligne_active,
      "la ligne d'agenda du chantier rangé est ATTÉNUÉE (#{ligne_rangee} vs #{ligne_active})"

    # ISC-1344 en agenda : les deux pastilles, sur la même ligne.
    ligne_annulee = find("[data-testid=agenda-event][title='Reunion annulee']", wait: ATTENTE_SERVEUR)
    assert ligne_annulee.find("[data-testid=cal-event-archived]", wait: ATTENTE_SERVEUR)
    assert ligne_annulee.find("[data-testid=cal-event-cancelled]", wait: ATTENTE_SERVEUR)
  end

  # ISC-1336 — le projet rangé revient DANS LA LISTE, sous son intitulé, et le
  # décocher le retire de l'écran comme n'importe quel autre.
  test "ISC-1336 la liste-filtre groupe les projets archivés et les décoche" do
    sign_in_as @patron
    visit calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)

    cliquer("[data-testid=calendar-projects-trigger]")
    assert_selector "dialog[data-testid=calendar-projects-modal][open]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=calendar-archived-group]", text: /projects archiv/i, wait: ATTENTE_SERVEUR

    cliquer("[data-testid=calendar-project-filter]", text: "Plantation Beauvechain")

    assert_no_selector "[data-testid=cal-event][title*='Chantier de plantation']", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=cal-event][title*='Bouturage de printemps']", wait: ATTENTE_SERVEUR
  end
end
