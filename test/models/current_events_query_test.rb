require "test_helper"

# ISC-1266→1270 (#1256) — « QUEL ÉVÉNEMENT EST EN COURS POUR MOI ? »
#
# Le banc de la requête qui alimente le bouton flottant au-dessus de la My Bar.
# Il porte les six bornes d'ISC-1267 une par une, l'isolation de hub, le public
# participants ∪ organisateurs, et l'arbitrage à un seul bouton.
class CurrentEventsQueryTest < ActiveSupport::TestCase
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
    @project = creer_projet(@hub, "Coordination")
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording
  end

  # ── ISC-1267 — la fenêtre d'un événement HORAIRE ────────────────────────────

  test "21 minutes avant le début : rien ; 19 minutes avant : le bouton" do
    start = Time.zone.parse("2026-09-17 14:00")
    evenement(debut: start, fin: start + 90.minutes, participants: [ @moi ])

    assert_nil courant(start - 21.minutes), "le bouton s'allume 20 minutes avant, pas 21"
    assert_not_nil courant(start - 19.minutes), "à H-19 le bouton doit être là"
  end

  test "pendant l'événement : le bouton ; une minute après la fin : rien" do
    start = Time.zone.parse("2026-09-17 14:00")
    finish = start + 90.minutes
    evenement(debut: start, fin: finish, participants: [ @moi ])

    assert_not_nil courant(start + 30.minutes)
    assert_not_nil courant(finish - 1.minute)
    assert_nil courant(finish + 1.minute)
  end

  test "sans heure de fin, la fenêtre dure une heure" do
    start = Time.zone.parse("2026-09-17 09:00")
    evenement(debut: start, fin: nil, participants: [ @moi ])

    assert_not_nil courant(start + 59.minutes)
    assert_nil courant(start + 61.minutes)
  end

  # ── ISC-1267 — la fenêtre d'un événement TOUTE LA JOURNÉE ───────────────────

  test "un événement toute la journée allume le bouton à 08:00 comme à 22:00" do
    day = Time.zone.parse("2026-09-17 00:00")
    evenement(debut: day, fin: day.end_of_day, all_day: true, participants: [ @moi ])

    assert_not_nil courant(Time.zone.parse("2026-09-17 08:00"))
    assert_not_nil courant(Time.zone.parse("2026-09-17 22:00"))
  end

  test "un événement toute la journée n'allume rien la veille ni le lendemain" do
    day = Time.zone.parse("2026-09-17 00:00")
    evenement(debut: day, fin: day.end_of_day, all_day: true, participants: [ @moi ])

    assert_nil courant(Time.zone.parse("2026-09-16 22:00"))
    assert_nil courant(Time.zone.parse("2026-09-18 08:00"))
  end

  test "les 20 minutes d'avance ne s'appliquent PAS à une journée entière" do
    day = Time.zone.parse("2026-09-17 00:00")
    evenement(debut: day, fin: day.end_of_day, all_day: true, participants: [ @moi ])

    # 23:45 la veille, c'est « 15 minutes avant » — mais une journée n'a pas de
    # quart d'heure de politesse : elle commence à 00:00.
    assert_nil courant(Time.zone.parse("2026-09-16 23:45"))
    assert_not_nil courant(Time.zone.parse("2026-09-17 00:01"))
  end

  # ── ISC-1267 — LE PIÈGE NUMÉRO UN : `TZ=UTC` EN PRODUCTION ──────────────────
  #
  # Le conteneur de prod tourne en `TZ=UTC`. Un calcul de bornes qui passerait
  # par `Date#to_time` (lequel prend le fuseau du PROCESSUS, pas celui de
  # l'application) décalerait la journée de deux heures l'été : le bouton d'une
  # journée « toute la journée » s'allumerait à 02:00 et resterait allumé
  # jusqu'à 01:59 le lendemain. Les deux assertions ci-dessous sont exactement
  # les deux minutes où ce décalage se voit.
  test "les bornes d'une journée entière sont celles du fuseau de l'APP, même avec TZ=UTC" do
    day = Time.zone.parse("2026-07-15 00:00") # juillet : Europe/Brussels = UTC+2
    evenement(debut: day, fin: day.end_of_day, all_day: true, participants: [ @moi ])

    avec_tz("UTC") do
      assert_equal "UTC", Time.now.zone, "le fuseau du PROCESSUS doit bien être UTC pour que ce banc prouve quelque chose"
      assert_not_nil courant(Time.zone.parse("2026-07-15 00:30")),
        "à 00:30 heure belge, la journée a commencé — un calcul en UTC la ferait commencer à 02:00"
      assert_nil courant(Time.zone.parse("2026-07-16 00:30")),
        "à 00:30 le lendemain, elle est finie — un calcul en UTC la laisserait courir jusqu'à 01:59"
    end
  end

  # ── ISC-1267 — la réunion explicitement en cours ────────────────────────────

  test "une réunion démarrée et jamais terminée prolonge la fenêtre, plafonnée à la fin de la journée" do
    start = Time.zone.parse("2026-09-17 09:00")
    entry = evenement(debut: start, fin: start + 1.hour, participants: [ @moi ])
    entry.update_columns(meeting_started_at: start, meeting_ended_at: nil)

    assert_not_nil courant(Time.zone.parse("2026-09-17 17:00")), "elle tourne encore : le bouton reste"
    assert_not_nil courant(Time.zone.parse("2026-09-17 23:58"))
    assert_nil courant(Time.zone.parse("2026-09-18 00:30")), "le plafond est la fin de la journée, pas l'éternité"
  end

  test "une réunion terminée ne prolonge rien" do
    start = Time.zone.parse("2026-09-17 09:00")
    entry = evenement(debut: start, fin: start + 1.hour, participants: [ @moi ])
    entry.update_columns(meeting_started_at: start, meeting_ended_at: start + 30.minutes)

    assert_nil courant(Time.zone.parse("2026-09-17 17:00"))
  end

  # 2026-10-28 (Michael) — marquée « terminée » avant l'heure de fin prévue :
  # le bouton « en cours » et la boule sur « Agenda » s'éteignent tout de suite.
  test "une réunion marquée terminée avant sa fin prévue n'allume plus rien" do
    start = Time.zone.parse("2026-09-17 09:00")
    entry = evenement(debut: start, fin: start + 150.minutes, participants: [ @moi ])
    entry.update_columns(meeting_started_at: start, meeting_ended_at: start + 60.minutes)

    assert_nil courant(start + 90.minutes), "terminée : plus de bouton, même avant 11 h 30"
  end

  # ── ISC-1266 — le public, l'isolation, ce qui est exclu ─────────────────────

  test "un ORGANISATEUR non listé comme participant a le bouton" do
    start = Time.zone.parse("2026-09-17 14:00")
    entry = evenement(debut: start, fin: start + 1.hour, participants: [])
    ecrire_en_tant_que(@moi) { entry.designate_organizers!([ @moi.id ]) }

    assert_not_nil courant(start + 10.minutes)
  end

  test "participant ET organisateur ne donne qu'UNE fenêtre, pas deux" do
    start = Time.zone.parse("2026-09-17 14:00")
    entry = evenement(debut: start, fin: start + 1.hour, participants: [ @moi ])
    ecrire_en_tant_que(@moi) { entry.designate_organizers!([ @moi.id ]) }

    assert_equal 1, fenetres(start + 10.minutes).size
  end

  test "un événement auquel on ne participe pas et qu'on n'organise pas n'allume rien" do
    start = Time.zone.parse("2026-09-17 14:00")
    evenement(debut: start, fin: start + 1.hour, participants: [ @autre ])

    assert_nil courant(start + 10.minutes)
  end

  test "ISOLATION HUB — un événement d'un AUTRE hub n'apparaît jamais, même pour qui appartient aux deux" do
    project_elsewhere = creer_projet(@ailleurs, "Coordination Catalunya")
    schedule_elsewhere = project_elsewhere.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording
    start = Time.zone.parse("2026-09-17 14:00")
    evenement(debut: start, fin: start + 1.hour, participants: [ @moi ],
              projet: project_elsewhere, parent: schedule_elsewhere)

    assert_nil courant(start + 10.minutes), "la requête part de Current.hub — rien d'un autre hub n'entre"
    # …et le même événement est bien là quand on regarde depuis SON hub : sans
    # ça, l'assertion ci-dessus passerait pour une raison sans rapport.
    assert_not_nil courant(start + 10.minutes, hub: @ailleurs)
  end

  test "un événement ANNULÉ n'allume rien" do
    start = Time.zone.parse("2026-09-17 14:00")
    entry = evenement(debut: start, fin: start + 1.hour, participants: [ @moi ])
    entry.update_columns(cancelled_at: Time.current)

    assert_nil courant(start + 10.minutes)
  end

  test "un événement ARCHIVÉ ou à la CORBEILLE n'allume rien" do
    start = Time.zone.parse("2026-09-17 14:00")
    entry = evenement(debut: start, fin: start + 1.hour, participants: [ @moi ])
    recording = entry.recording

    recording.update_columns(status: "archived")
    assert_nil courant(start + 10.minutes)

    recording.update_columns(status: "trashed")
    assert_nil courant(start + 10.minutes)
  end

  # Le lecteur est ici `@autre` — simple MEMBRE du hub. `users(:one)` est admin
  # des deux hubs des fixtures, et un admin voit tous les projets par
  # construction (`Project.accessible_to`) : il ne pourrait rien prouver ici.
  test "un événement d'un projet que ce lecteur ne peut pas ouvrir n'allume rien" do
    closed = creer_projet(@hub, "Cercle fermé", access: "invite_only")
    schedule_closed = closed.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording
    start = Time.zone.parse("2026-09-17 14:00")
    evenement(debut: start, fin: start + 1.hour, participants: [ @autre ],
              projet: closed, parent: schedule_closed)

    assert_nil courant(start + 10.minutes, user: @autre),
      "être invité à l'événement n'ouvre pas un projet où l'on n'est pas membre"
  end

  # ── ISC-1270 — un seul bouton, jamais une pile ──────────────────────────────

  test "trois événements qui se chevauchent : UN seul bouton, celui commencé le plus récemment" do
    base = Time.zone.parse("2026-09-17 14:00")
    evenement(debut: base, fin: base + 4.hours, participants: [ @moi ], titre: "Le plus ancien")
    expected = evenement(debut: base + 2.hours, fin: base + 4.hours, participants: [ @moi ], titre: "Le plus récent")
    evenement(debut: base + 1.hour, fin: base + 4.hours, participants: [ @moi ], titre: "Celui du milieu")

    instant = base + 2.hours + 10.minutes
    pane = courant(instant)
    assert_not_nil pane
    assert_equal expected.recording.id, pane.recording_id
    assert_equal "Le plus récent", pane.title
    # Les trois sont bien en cours : c'est l'ARBITRAGE qui est testé, pas un
    # filtre qui en aurait écarté deux.
    assert_equal 3, fenetres(instant).size
  end

  private

  def creer_projet(hub, name, createur: @moi, access: nil)
    attrs = { hub:, name: name, kind: "circle", creator: createur }
    project = ecrire_en_tant_que(createur) { Project.create!(**attrs) }
    project.update_column(:access, access) if access
    project.project_memberships.find_or_create_by!(user: createur)
    project
  end

  def evenement(debut:, fin:, participants:, all_day: false, titre: "Réunion d'équipe",
                projet: @project, parent: @schedule, createur: @moi)
    recording = ecrire_en_tant_que(createur) do
      Recording.compose!(
        bucket: projet, creator: createur, parent:,
        recordable: ScheduleEntry.new(starts_at: debut, ends_at: fin, all_day:),
        title: titre
      )
    end
    entry = recording.recordable
    participants.each { |u| entry.schedule_entry_participants.create!(user: u) }
    entry
  end

  def requete(instant, hub: @hub, user: @moi)
    CurrentEventsQuery.new(user:, hub:, now: instant)
  end

  def courant(instant, hub: @hub, user: @moi) = requete(instant, hub:, user:).current
  def fenetres(instant, hub: @hub, user: @moi) = requete(instant, hub:, user:).windows

  # Force le fuseau du PROCESSUS — ce que `TZ=UTC` fait en production. Ruby relit
  # `ENV["TZ"]` à chaque conversion locale ; la restauration est en `ensure`.
  def avec_tz(zone)
    former = ENV["TZ"]
    ENV["TZ"] = zone
    yield
  ensure
    ENV["TZ"] = former
  end
end
