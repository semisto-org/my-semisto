require "test_helper"

# ISC-1039→1043 (#1161) — ANNULER un événement sans le supprimer, À L'ÉCRAN.
#
# Ce que ce banc tient, et que le banc modèle ne peut pas tenir : le geste est
# OFFERT aux deux endroits (le ··· de la page, la barre de la modale), l'état
# se VOIT partout (calendrier de projet, calendrier du hub, agenda, bandeau
# multi-jours, Mes événements, la fiche), et il ne se pose JAMAIS par l'édition.
#
# `view: "calendar"` sur les GET qui interrogent la GRILLE : depuis #580 le
# calendrier s'ouvre sur l'agenda.
class ScheduleCancellationWebTest < ActionDispatch::IntegrationTest
  # ── #1360 (ISC-1430→1431) — L'INSTANT EST CHOISI, PAS SUBI ──────────────────
  #
  # Ce fichier exerce `MyEventsController`, la seconde des deux surfaces bornées
  # à la journée de `app/` (l'autre, `CurrentEventsQuery`, a été traitée par
  # #1349). Sa ligne 23 découpe la liste en deux d'après le CALENDRIER :
  # `starts_at.to_date == Date.current` sépare « À faire aujourd'hui » de
  # « À venir ». Devant cette borne-là, une borne RELATIVE qui peut franchir
  # minuit change la page sans changer le verdict.
  #
  # Mesuré le 2026-09-21 par une sonde posée sur le contrôleur, même test, cinq
  # horloges, `main` pure — l'événement « Point imminent » est posé à
  # `20.minutes.from_now` :
  #
  #   t=2026-03-11 12:00  @today=1  @upcoming=0  titres_du_jour=[Point imminent]
  #   t=2026-03-11 22:30  @today=1  @upcoming=0  titres_du_jour=[Point imminent]
  #   t=2026-03-11 02:30  @today=1  @upcoming=0  titres_du_jour=[Point imminent]
  #   t=2026-10-25 03:30  @today=1  @upcoming=0  titres_du_jour=[Point imminent]
  #   t=2026-03-29 23:45  @today=0  @upcoming=1  titres_du_jour=[]        ← ICI
  #
  # Passé 23h40, les vingt minutes tombent LE LENDEMAIN : la ligne quitte « À
  # faire aujourd'hui » et le banc reste VERT, parce qu'aucune de ses assertions
  # ne distinguait les deux sections. C'est un FAUX VERT — il ne rougit jamais,
  # il cesse simplement d'exercer ce qu'il prétend exercer, vingt minutes par
  # nuit. Deux gestes le referment, et il faut les deux :
  #
  #   1. le temps est FIGÉ une fois, en `setup` (ici) ;
  #   2. le test NOMME la section, en lisant le vide de « À faire aujourd'hui »
  #      (`ui.cal_nothing_today`) — sans quoi figer l'instant ne prouverait rien.
  #
  # Le geste est celui de #1349 : un littéral lu par `Time.zone.parse`, donc
  # dans `Europe/Brussels` et jamais en UTC — un instant posé en UTC se
  # déplacerait d'une à deux heures selon la saison, c'est-à-dire le même défaut
  # sous un autre nom. Le 11 mars 2026 est un mercredi ordinaire, loin des deux
  # bascules d'heure (29/03 et 25/10) ; midi laisse onze heures de marge à la
  # seule borne du fichier qui puisse franchir minuit. Un garde ci-dessous refait
  # le calcul à chaque run et NOMME la borne qui déborderait.
  INSTANT = "2026-03-11 12:00".freeze

  setup do
    travel_to instant
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @user, access: "all_access")
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @autre)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 10, 1, 10)),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
  end

  # ── Le garde de l'instant ───────────────────────────────────────────────────
  #
  # ISC-1431 — il ne mesure pas le produit, il mesure le banc : si quelqu'un
  # déplace `INSTANT` vers une heure qui fait franchir minuit à l'une des bornes
  # du fichier, il l'apprend ici, en une ligne qui nomme la borne — et non trois
  # mois plus tard, sur une assertion d'affichage qui, elle, ne rougira pas.
  test "l'instant de référence tient toutes les bornes du fichier dans UNE journée" do
    assert_operator (instant + 2.days), :<=, (instant + 7.days).end_of_day,
      "la borne du panneau (`2.days.from_now`) sort de la fenêtre de sept jours de `MyEventsController#tray` depuis #{INSTANT}"
  end

  # ── Le geste ────────────────────────────────────────────────────────────────

  test "le ··· de la page porte « Annuler l'événement… », puis « Rétablir l'événement »" do
    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=event-cancel-open]", 1
    assert_select "[data-testid=event-cancel-reason]", 1
    assert_select "[data-testid=event-reinstate]", 0
    assert_select "[data-testid=event-cancel-open]", text: "Annuler l'événement…"

    @entry.cancel!(@user)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=event-reinstate]", 1
    assert_select "[data-testid=event-cancel-open]", 0
    assert_select "[data-testid=event-reinstate]", text: "Rétablir l'événement"
  end

  test "la barre d'actions de la MODALE porte le même geste" do
    get schedule_entry_path(@recording), headers: { "Turbo-Frame" => "schedule_modal" }
    assert_response :success
    assert_select "[data-testid=event-cancel-open]", 1
  end

  test "un PARENT DE SÉRIE n'expose pas le geste — on annule depuis une occurrence" do
    serie = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                               recordable: ScheduleEntry.new(starts_at: 3.days.from_now,
                                                             recurrence: "weekly", recurrence_role: "series"),
                               title: "Point hebdo")
    get schedule_entry_path(serie)
    assert_response :success
    assert_select "[data-testid=event-cancel-open]", 0
    assert_select "[data-testid=event-reinstate]", 0
  end

  test "POST annule, DELETE rétablit, et les deux le disent en français" do
    post schedule_entry_cancellation_path(@recording), params: { reason: "Reporté au 12 octobre" }
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal "Événement annulé.", flash[:notice]
    assert @entry.reload.cancelled?
    assert_equal "Reporté au 12 octobre", @entry.cancellation_reason

    delete schedule_entry_cancellation_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal "Événement rétabli.", flash[:notice]
    assert_not @entry.reload.cancelled?
  end

  test "un refus du modèle redevient une phrase, jamais une 500" do
    @entry.cancel!(@user)
    post schedule_entry_cancellation_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_match(/déjà annulé/, flash[:alert])
  end

  # ISC-4 — l'isolation ne se délègue pas au bouton qu'on a bien voulu rendre.
  test "un événement d'un AUTRE hub ne s'annule pas" do
    autre_hub = hubs(:catalunya)
    autre_projet = Project.create!(hub: autre_hub, name: "Fora", kind: "circle", creator: @user)
    agenda = autre_projet.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    ailleurs = Recording.compose!(bucket: autre_projet, creator: @user, parent: agenda,
                                  recordable: ScheduleEntry.new(starts_at: 2.days.from_now), title: "Ailleurs")

    post schedule_entry_cancellation_path(ailleurs)
    assert_response :not_found
    assert_not ailleurs.recordable.reload.cancelled?
  end

  test "l'ÉDITION ne pose pas l'état d'annulation — une seule porte" do
    patch schedule_entry_path(@recording),
          params: { schedule_entry: { title: "Semisto Day — automne", cancelled_at: Time.current.iso8601,
                                      cancellation_reason: "forgé" } }
    assert_response :redirect
    assert_not @entry.reload.cancelled?
    assert_nil @entry.cancellation_reason
  end

  # ── Le rendu ────────────────────────────────────────────────────────────────

  test "la puce du calendrier du HUB est barrée elle aussi — une seule règle" do
    @entry.cancel!(@user)
    get calendar_path(month: "2026-10", view: "calendar")
    assert_response :success
    assert_select "[data-testid=cal-event-cancelled]", minimum: 1
  end

  test "le TRAY de « Mes événements » barre la ligne sans la retirer" do
    proche = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                recordable: ScheduleEntry.new(starts_at: 2.days.from_now),
                                title: "Réunion de la semaine")
    proche.recordable.designate_participants!([ @user.id ])
    proche.recordable.cancel!(@user)

    get my_events_tray_path
    assert_response :success
    assert_match "Réunion de la semaine", response.body
    assert_select "[data-testid=tray-row] .line-through", minimum: 1
  end

  test "la RECHERCHE trouve toujours un événement annulé, et le montre barré" do
    @entry.cancel!(@user)
    get search_path(q: "Semisto Day")
    assert_response :success
    assert_select "[data-testid=search-result]", minimum: 1
    assert_select "[data-testid=cal-event-cancelled]", minimum: 1
  end

  # ── La fiche ────────────────────────────────────────────────────────────────

  test "la fiche porte le bandeau, le titre barré, aucun geste de réunion, et son fil ouvert" do
    @entry.designate_organizers!([ @user.id ])
    @entry.cancel!(@user, reason: "Trop peu d'inscrits")

    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=event-cancelled-banner]", 1
    assert_select "[data-testid=event-cancelled-reason]", text: "Trop peu d'inscrits"
    assert_select "[data-testid=event-title].line-through", 1
    # Les gestes de réunion s'effacent…
    assert_select "[data-testid=meeting-start]", 0
    assert_select "[data-testid=meeting-link-create]", 0
    assert_select "[data-testid=meeting-held]", 0
    # … « Modifier » reste (changer la date puis rétablir = le report), et le fil
    # de commentaires aussi — c'est là qu'on discute du report.
    assert_select "[data-testid=event-edit]", minimum: 1
    assert_select "[data-testid=comment-form]", minimum: 1
  end

  test "la MODALE de la fiche porte le bandeau elle aussi" do
    @entry.cancel!(@user)
    get schedule_entry_path(@recording), headers: { "Turbo-Frame" => "schedule_modal" }
    assert_response :success
    assert_select "[data-testid=event-cancelled-banner]", 1
  end

  # ── Prévenir ────────────────────────────────────────────────────────────────

  test "la ligne Hey! rend la phrase en FRANÇAIS, motif compris — jamais un humanize" do
    @entry.designate_participants!([ @autre.id ])
    @entry.cancel!(@user, reason: "Reporté au 12 octobre")

    sign_in_as @autre
    post switch_hub_path(@hub)
    get panneau_notifications_path
    assert_response :success
    assert_match "a annulé", response.body
    assert_select "[data-testid=notif-cancel-reason]", text: "(Reporté au 12 octobre)"
    assert_no_match(/Cancelled/, response.body)
  end

  private

  # L'instant de référence, relu à chaque appel plutôt que gelé dans une
  # constante : `Time.zone` n'est sûr qu'une fois l'application chargée, et une
  # constante calculée au chargement du fichier dépendrait de l'ordre des
  # `require`. (Même geste que `current_event_button_test`, #1349.)
  def instant = Time.zone.parse(INSTANT)
end
