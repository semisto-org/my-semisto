require "test_helper"

# #1273 (ISC-1335→1346) — ARCHIVER RANGE, ÇA N'EFFACE PAS L'HISTOIRE.
#
# Quand un chantier est fini, on l'archive — c'est le geste évident. Mais le
# calendrier global sert AUSSI d'historique du collectif : « c'était quand, la
# plantation de Beauvechain ? ». Avant ce banc, archiver un projet retirait ses
# événements de l'écran ET retirait le projet de la liste-filtre : rien ne disait
# qu'il manquait quelque chose, et l'utilisateur était mis devant un choix qu'il
# ne devrait pas avoir à faire — ranger le projet, ou garder son histoire.
#
# Décision Michael, 2026-09-17 : les événements des projets archivés reviennent
# TOUJOURS, sans bascule ni paramètre, et le flux iCal suit.
#
# Ce banc mesure autant l'ouverture que ce qui NE s'ouvre PAS, et c'est le point
# dur : la corbeille, les gabarits, la couche TÂCHES et le composer.
class CalendarArchivedProjectsTest < ActionDispatch::IntegrationTest
  setup do
    @hub    = hubs(:wallonie)
    @patron = users(:one) # admin du hub

    @actif   = projet_avec_agenda("Pepiniere ecole")
    @archive = projet_avec_agenda("Plantation Beauvechain")

    @evt_actif   = evenement(@actif,   titre: "Bouturage de printemps")
    @evt_archive = evenement(@archive, titre: "Chantier de plantation")
    @tache_archive = tache(@archive, titre: "Commander les paillis")

    @archive.archive!

    sign_in_as @patron
    post switch_hub_path(@hub)
  end

  # ── Fabriques ───────────────────────────────────────────────────────────────

  def projet_avec_agenda(nom, hub: @hub, **attrs)
    projet = Project.create!(hub: hub, name: nom, kind: "circle", access: "all_access",
                             creator: @patron, **attrs)
    projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron)
    projet
  end

  def evenement(projet, titre:, starts_at: nil, ends_at: nil, all_day: false)
    starts_at ||= jour_du_mois(10).noon
    Recording.compose!(
      bucket: projet, creator: @patron,
      parent: projet.tools.find_by(kind: "schedule").root_recording,
      recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, all_day: all_day),
      title: titre
    )
  end

  def tache(projet, titre:, due_on: nil)
    due_on ||= jour_du_mois(10)
    set  = projet.install_tool!(kind: "todoset", name: "To-dos", creator: @patron).root_recording
    list = Recording.compose!(bucket: projet, creator: @patron, parent: set,
                             recordable: Todolist.new, title: "Liste #{titre}")
    Recording.compose!(bucket: projet, creator: @patron, parent: list,
                       recordable: Todo.new(due_on: due_on), title: titre)
  end

  # Un jour du mois COURANT, jamais `Date.current + n` : un décor posé au 28 d'un
  # mois de 30 jours déborderait sur le mois suivant et sortirait de la grille
  # demandée — le banc échouerait alors une semaine par mois, pour rien.
  def jour_du_mois(n) = Date.current.beginning_of_month + (n - 1)

  # Un multi-jours de trois jours ne rend UN bandeau que s'il tient dans une
  # semaine de la grille (lundi à dimanche). Le 8 du mois tombait un dimanche en
  # novembre 2026 : le bandeau se coupait en deux et le banc virait au rouge.
  # Le premier lundi APRÈS le 1er tombe entre le 2 et le 8 : lundi + 2 reste
  # dans le mois et dans la même semaine.
  def lundi_du_mois = Date.current.beginning_of_month.next_occurring(:monday)

  def items
    @controller.view_assigns["items_by_day"].values.flatten
  end

  # ── ISC-1335 — l'événement d'un projet archivé revient, sans rien poser ──────

  test "ISC-1335 l'événement d'un projet archivé est dans la grille mensuelle" do
    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_match "Bouturage de printemps", response.body
    assert_match "Chantier de plantation", response.body,
      "c'est TOUTE la demande : le calendrier est l'historique, pas la liste des chantiers en cours"
  end

  test "ISC-1335 l'événement d'un projet archivé est dans la vue Agenda" do
    get calendar_path(view: "agenda", ancienne: 1)
    assert_response :success
    assert_match "Chantier de plantation", response.body
    assert_select "[data-testid=agenda-event]", 2
  end

  test "ISC-1335 un multi-jours d'un projet archivé rend son bandeau de semaine" do
    debut = lundi_du_mois
    evenement(@archive, titre: "Semaine de chantier", starts_at: debut.to_time,
              ends_at: (debut + 2).to_time, all_day: true)

    get calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_response :success
    assert_select "[data-testid=cal-event-span]", 1
    assert_match "Semaine de chantier", response.body
  end

  # ── ISC-1336 — le projet revient dans la liste-filtre, dans son groupe ───────

  test "ISC-1336 le projet archivé est listé, après les actifs, sous « Projets archivés »" do
    get calendar_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=calendar-project-filter]", text: /Pepiniere ecole/, count: 1
    assert_select "[data-testid=calendar-project-filter]", text: /Plantation Beauvechain/, count: 1
    assert_select "[data-testid=calendar-archived-group]", text: "Projets archivés", count: 1

    # « Après les projets actifs » se mesure sur l'ORDRE du document, pas sur une
    # impression : l'intitulé du groupe doit tomber entre les deux projets.
    corps      = response.body
    pos_actif  = corps.index("Pepiniere ecole")
    pos_groupe = corps.index("Projets archivés")
    pos_arch   = corps.index("Plantation Beauvechain")
    assert pos_actif < pos_groupe, "le groupe des archivés vient APRÈS les projets actifs"
    assert pos_groupe < pos_arch,  "l'intitulé annonce le groupe, il ne le suit pas"
  end

  test "ISC-1336 décocher le projet archivé retire ses événements comme n'importe quel autre" do
    get calendar_path(view: "calendar", project_ids: [ @actif.id ], ancienne: 1)
    assert_response :success
    assert_match "Bouturage de printemps", response.body
    assert_no_match(/Chantier de plantation/, response.body)

    get calendar_path(view: "calendar", project_ids: [ @archive.id ], ancienne: 1)
    assert_response :success
    assert_match "Chantier de plantation", response.body
    assert_no_match(/Bouturage de printemps/, response.body)
  end

  # ── ISC-1337 — le marqueur est posé UNE FOIS, par le contrôleur ──────────────

  test "ISC-1337 le drapeau archived est porté par l'item, pas recalculé en vue" do
    get calendar_path(view: "calendar", ancienne: 1)
    assert_equal true,  items.find { |i| i[:recording].id == @evt_archive.id }[:archived]
    assert_equal false, items.find { |i| i[:recording].id == @evt_actif.id }[:archived]
  end

  test "ISC-1337 la puce d'un événement archivé porte la pastille, l'autre non" do
    get calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_response :success
    assert_select "[data-testid=cal-event]", 2
    # #1379 (ISC-1469) — la vue Calendrier porte aussi l'agenda du TÉLÉPHONE
    # (masqué au-delà de 768 px) : la pastille se compte DANS la grille.
    assert_select "[data-testid=calendar-grid] [data-testid=cal-event-archived]", 1
    assert_select "[data-testid=calendar-grid] [data-testid=cal-event-archived]", text: "Archivé"
  end

  test "ISC-1337 la ligne d'agenda d'un événement archivé porte la pastille" do
    get calendar_path(view: "agenda", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=agenda-event] [data-testid=cal-event-archived]", 1
  end

  test "ISC-1337 le bandeau d'un multi-jours archivé porte la pastille" do
    debut = lundi_du_mois
    evenement(@archive, titre: "Semaine de chantier", starts_at: debut.to_time,
              ends_at: (debut + 2).to_time, all_day: true)

    get calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_select "[data-testid=cal-event-span] [data-testid=cal-event-archived]", 1
  end

  # ── ISC-1338 — ce qui NE rentre pas : corbeille et gabarits ──────────────────

  test "ISC-1338 un projet en corbeille et un gabarit restent invisibles" do
    corbeille = projet_avec_agenda("Projet corbeille")
    evenement(corbeille, titre: "Evenement corbeille")
    corbeille.update!(status: "trashed")

    gabarit = projet_avec_agenda("Projet gabarit", is_template: true)
    evenement(gabarit, titre: "Evenement gabarit")

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_no_match(/Evenement corbeille/, response.body)
    assert_no_match(/Evenement gabarit/,   response.body)
    assert_select "[data-testid=calendar-project-filter]", text: /Projet corbeille/, count: 0
    assert_select "[data-testid=calendar-project-filter]", text: /Projet gabarit/,   count: 0
  end

  test "ISC-1338 un project_ids forgé ne ressuscite pas un projet corbeillé" do
    corbeille = projet_avec_agenda("Projet corbeille")
    evenement(corbeille, titre: "Evenement corbeille")
    corbeille.update!(status: "trashed")

    get calendar_path(view: "calendar", project_ids: [ corbeille.id ], ancienne: 1)
    assert_response :success
    assert_no_match(/Evenement corbeille/, response.body)
    assert_select "[data-testid=calendar-project-filter]", text: /Projet corbeille/, count: 0
  end

  # ── ISC-1339 — LA COUCHE TÂCHES NE S'ÉLARGIT PAS ────────────────────────────

  test "ISC-1339 une tâche datée d'un projet archivé n'apparaît dans aucune lecture" do
    %w[tasks events_tasks].each do |mode|
      get calendar_path(view: "calendar", show: mode, ancienne: 1)
      assert_response :success
      assert_no_match(/Commander les paillis/, response.body,
        "mode #{mode} : une tâche est un engagement EN COURS, pas une pièce d'archive")
    end

    get calendar_path(view: "agenda", show: "events_tasks", ancienne: 1)
    assert_no_match(/Commander les paillis/, response.body)
  end

  test "ISC-1339 une tâche à plage d'un projet archivé ne devient pas un bandeau" do
    debut = lundi_du_mois
    set  = @archive.install_tool!(kind: "todoset", name: "To-dos", creator: @patron).root_recording
    list = Recording.compose!(bucket: @archive, creator: @patron, parent: set,
                              recordable: Todolist.new, title: "Liste plage")
    Recording.compose!(bucket: @archive, creator: @patron, parent: list,
                       recordable: Todo.new(starts_on: debut, due_on: debut + 2),
                       title: "Plage archivee")

    get calendar_path(view: "calendar", show: "events_tasks", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_response :success
    assert_no_match(/Plage archivee/, response.body)
    assert_select "[data-testid=cal-band-todo]", 0
  end

  # ── ISC-1340 — LE COMPOSER N'ÉCRIT PAS DANS UN PROJET RANGÉ ─────────────────

  test "ISC-1340 le composer ne propose aucun projet archivé en cible" do
    get new_calendar_event_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=target-project-select] option[value='#{@actif.id}']", 1
    assert_select "[data-testid=target-project-select] option[value='#{@archive.id}']", 0
  end

  test "ISC-1340 un POST forgé sur un projet archivé ne crée rien et refuse proprement" do
    assert_no_difference -> { ScheduleEntry.count } do
      post calendar_events_path, params: {
        target_project_id: @archive.id,
        schedule_entry: { title: "Reunion forcee", starts_at: jour_du_mois(12).noon.to_s,
                          all_day: "0", recurrence: "none" }
      }
    end
    # Le refus est PROPRE : la porte dit non (redirection + alerte), elle ne
    # laisse pas la garde du modèle lever une exception sur le chemin de rendu.
    assert_redirected_to new_calendar_event_path
    assert_equal I18n.t("flash.calendar.no_project"), flash[:alert]
  end

  # ── ISC-1341 — le flux iCal suit, sur les ÉVÉNEMENTS seulement ──────────────

  test "ISC-1341 le flux iCal contient le VEVENT du projet archivé, pas sa tâche" do
    token = @patron.signed_id(purpose: :calendar_feed)

    get calendar_feed_path(token: token, hub_id: @hub.id, show: "events_tasks")
    assert_response :success
    assert_match "BEGIN:VCALENDAR", response.body
    assert_match "Bouturage de printemps", response.body
    assert_match "Chantier de plantation", response.body,
      "« et le flux iCal suit » — un abonné qui range son chantier ne perd pas son historique"
    assert_no_match(/Commander les paillis/, response.body,
      "seuls les ÉVÉNEMENTS s'élargissent : la couche tâches du flux ne bouge pas")
  end

  # L'élargissement du flux ne porte QUE sur les projets que l'abonné pouvait
  # déjà lire : un `invite_only` dont il n'est pas membre reste dehors, archivé
  # ou pas — la base de recordings du flux n'a pas bougé (`visible_recordings`).
  test "ISC-1341 le flux n'ouvre pas un projet archivé que l'abonné ne pouvait pas lire" do
    ferme = projet_avec_agenda("Chantier ferme", access: "invite_only")
    evenement(ferme, titre: "Reunion fermee")
    ferme.archive!

    abonne = users(:two) # membre du hub, PAS admin
    token  = abonne.signed_id(purpose: :calendar_feed)

    get calendar_feed_path(token: token, hub_id: @hub.id)
    assert_response :success
    assert_no_match(/Reunion fermee/, response.body)
  end

  # ── ISC-1342 — la bascule d'outil prime, actif ou archivé ───────────────────

  test "ISC-1342 un projet archivé au calendrier ÉTEINT reste hors écran et hors flux" do
    eteint = projet_avec_agenda("Chantier eteint")
    evenement(eteint, titre: "Evenement eteint")
    eteint.tools.find_by(kind: "schedule").update!(enabled: false)
    eteint.archive!

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_no_match(/Evenement eteint/, response.body)
    assert_select "[data-testid=calendar-project-filter]", text: /Chantier eteint/, count: 0

    get calendar_feed_path(token: @patron.signed_id(purpose: :calendar_feed), hub_id: @hub.id)
    assert_response :success
    assert_no_match(/Evenement eteint/, response.body)
  end

  # ── ISC-1343 — l'isolation inter-hubs est intacte ───────────────────────────

  test "ISC-1343 un projet archivé d'un AUTRE hub n'apparaît jamais" do
    ailleurs = projet_avec_agenda("Projecte arxivat", hub: hubs(:catalunya))
    evenement(ailleurs, titre: "Reunio arxivada")
    ailleurs.archive!

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_no_match(/Reunio arxivada/, response.body)
    assert_select "[data-testid=calendar-project-filter]", text: /Projecte arxivat/, count: 0

    # Et le forçage par l'URL ne le ressuscite pas : l'intersection se fait sur
    # `readable_projects`, borné au hub courant.
    get calendar_path(view: "calendar", project_ids: [ ailleurs.id ], ancienne: 1)
    assert_response :success
    assert_no_match(/Reunio arxivada/, response.body)

    # Le flux iCal du hub courant non plus.
    get calendar_feed_path(token: @patron.signed_id(purpose: :calendar_feed), hub_id: @hub.id)
    assert_response :success
    assert_no_match(/Reunio arxivada/, response.body)
  end

  # ── ISC-1344 — les deux marqueurs coexistent ────────────────────────────────

  test "ISC-1344 un événement annulé dans un projet archivé porte SES DEUX pastilles" do
    @evt_archive.recordable.update!(cancelled_at: Time.current, cancelled_by: @patron)

    get calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_response :success
    # #1379 (ISC-1469) — compté dans la grille : l'agenda du téléphone est là aussi.
    assert_select "[data-testid=calendar-grid] [data-testid=cal-event-archived]", 1
    assert_select "[data-testid=calendar-grid] [data-testid=cal-event-cancelled]", 1

    item = items.find { |i| i[:recording].id == @evt_archive.id }
    assert_equal true, item[:archived]
    assert_equal true, item[:cancelled]
  end

  # `not_in_cancelled_activity` (#995) gouverne les séances d'un cursus ANNULÉ, et
  # l'ouverture aux archives ne l'a pas emporté : un projet academy annulé reste
  # hors calendrier, archivé ou non.
  test "ISC-1344 un projet academy annulé reste soumis à not_in_cancelled_activity" do
    cursus = projet_avec_agenda("Cursus annule", kind: "academy")
    evenement(cursus, titre: "Seance annulee")
    cursus.update!(academy_status: "cancelled")
    cursus.archive!

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_no_match(/Seance annulee/, response.body)
  end

  # ── ISC-1346 — aucun texte en dur ───────────────────────────────────────────

  test "ISC-1346 les libellés neufs sont des clés i18n rendues en français" do
    assert_equal "Archivé",         I18n.t("ui.event_archived_pill", locale: :fr)
    assert_equal "Projets archivés", I18n.t("ui.projets_archives", locale: :fr)
    assert_no_match(/translation missing/i, I18n.t("ui.event_archived_pill_title", locale: :fr))

    get calendar_path(view: "calendar", ancienne: 1)
    assert_no_match(/translation missing/i, response.body)
  end
end
