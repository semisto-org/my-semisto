require "test_helper"

# ISC-1253→1263 (#1255) — LE MODE RÉUNION, au modèle.
#
# La case qui remplace D1 : un événement du calendrier n'est pas toujours une
# réunion (visite de terrain, journée de travail à la pépinière, team building).
# Ce qui se prouve ici : le défaut, la bascule et ses refus, les gardes d'écriture
# — y compris PAR LA CONSOLE, donc hors contrôleur —, les deux régimes du
# pointage des heures, et l'aller-retour SANS PERTE.
class ScheduleEntryModeReunionTest < ActiveSupport::TestCase
  setup do
    @organisateur = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @organisateur, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organisateur).root_recording
    @entry = compose_entry("Semisto Day — automne", 2.days.from_now)
    @entry.designate_organizers!([ @organisateur.id ])
  end

  # ── ISC-1253 — le champ et son défaut ───────────────────────────────────────

  test "le mode réunion est ACTIF par défaut — sur une entrée neuve comme sur une entrée composée" do
    assert ScheduleEntry.new.meeting_mode?, "un ScheduleEntry.new naît en mode réunion"
    assert @entry.reload.meeting_mode?
  end

  test "une instance de série matérialisée naît elle aussi en mode réunion" do
    serie = compose_entry("Weekly", 1.day.from_now)
    serie.update!(recurrence: "weekly", recurrence_role: "series")
    RecurrenceExpander.expand!(serie, until_date: 1.month.from_now.to_date)

    instances = serie.series_instances
    assert instances.any?, "la série doit avoir matérialisé des occurrences"
    assert instances.all?(&:meeting_mode?), "le défaut de la colonne vaut aussi pour les occurrences"
  end

  # ── ISC-1255/1256 — la bascule, ses gardes ──────────────────────────────────

  test "la bascule est explicite et idempotente dans les deux sens" do
    @entry.set_meeting_mode!(false, @organisateur)
    assert_not @entry.reload.meeting_mode?
    @entry.set_meeting_mode!(false, @organisateur)
    assert_not @entry.reload.meeting_mode?, "rejouer le même geste ne retourne pas l'état"

    @entry.set_meeting_mode!(true, @organisateur)
    assert @entry.reload.meeting_mode?
  end

  test "seul un organisateur bascule le mode réunion" do
    assert_raises(ScheduleEntry::NotOrganizerError) { @entry.set_meeting_mode!(false, @participant) }
    assert_raises(ScheduleEntry::NotOrganizerError) { @entry.set_meeting_mode!(false, nil) }
    assert @entry.reload.meeting_mode?, "rien ne bouge sur un refus"
  end

  test "ISC-1256 — on ne DÉSACTIVE pas pendant que la réunion tourne, et le refus est nommé" do
    @entry.start_meeting!(@organisateur)
    assert_raises(ScheduleEntry::MeetingRunning) { @entry.set_meeting_mode!(false, @organisateur) }
    assert @entry.reload.meeting_mode?

    # ACTIVER pendant une réunion en cours n'a rien d'illégal : c'est déjà l'état.
    @entry.set_meeting_mode!(true, @organisateur)
    assert @entry.reload.meeting_mode?

    # Terminer rouvre la porte.
    @entry.end_meeting!(@organisateur)
    @entry.set_meeting_mode!(false, @organisateur)
    assert_not @entry.reload.meeting_mode?
  end

  # ── ISC-1260 — la garde est AU MODÈLE, prouvée PAR LA CONSOLE ───────────────

  test "ISC-1260 — hors mode réunion, l'ODJ refuse toute écriture, même hors requête" do
    @entry.set_meeting_mode!(false, @organisateur)

    assert_nil Current.user, "ce test écrit comme la console : aucun utilisateur courant"
    assert_raises(ScheduleEntry::NotAMeeting) do
      @entry.agenda_items.create!(kind: "point", title: "Un point qui ne devrait pas exister")
    end
    assert_equal 0, @entry.agenda_items.count
  end

  test "ISC-1260 — hors mode réunion, un point EXISTANT ne se modifie ni ne se supprime" do
    point = @entry.agenda_items.create!(kind: "point", title: "Budget", position: 0)
    @entry.set_meeting_mode!(false, @organisateur)

    assert_raises(ScheduleEntry::NotAMeeting) { point.update!(title: "Autre chose") }
    assert_raises(ScheduleEntry::NotAMeeting) { point.destroy! }
    assert_raises(ScheduleEntry::NotAMeeting) { point.cover!(@organisateur) }
    assert_raises(ScheduleEntry::NotAMeeting) { AgendaItem.reorder!(@entry, [ { id: point.id, position: 3 } ]) }
    assert_equal "Budget", point.reload.title
  end

  test "ISC-1260 — hors mode réunion, les gestes de réunion refusent tous, par la console" do
    @entry.set_meeting_mode!(false, @organisateur)

    assert_raises(ScheduleEntry::NotAMeeting) { @entry.start_meeting!(@organisateur) }
    assert_raises(ScheduleEntry::NotAMeeting) { @entry.end_meeting!(@organisateur) }
    assert_raises(ScheduleEntry::NotAMeeting) { @entry.record_past_meeting!(@organisateur) }
    assert_raises(ScheduleEntry::NotAMeeting) { @entry.move_to_agenda_item!(nil, @organisateur) }
    assert_raises(ScheduleEntry::NotAMeeting) { @entry.finish_current_agenda_item!(@organisateur) }
    assert_raises(ScheduleEntry::NotAMeeting) { @entry.advance_to_next_uncovered!(@organisateur) }
    assert_raises(ScheduleEntry::NotAMeeting) { @entry.request_minutes!(@organisateur) }
    assert_raises(ScheduleEntry::NotAMeeting) { @entry.write_minutes_by_hand!(@organisateur, "<p>Non</p>") }
    assert_raises(ScheduleEntry::NotAMeeting) { @entry.write_nova_minutes!("<p>Non</p>") }
    assert_raises(ScheduleEntry::NotAMeeting) do
      MeetingTranscript.deposer_json!(entry: @entry, by: @organisateur,
                                      contenu: [ { "speaker" => "A", "text" => "bonjour" } ])
    end
    assert_nil @entry.reload.meeting_started_at
  end

  test "ISC-1260 — le type de réunion ne s'assigne que sur un événement en mode réunion" do
    @entry.set_meeting_mode!(false, @organisateur)
    assert_raises(ScheduleEntry::NotAMeeting) { @entry.assign_meeting_type!(name: "Semisto Day") }
    assert_nil @entry.reload.meeting_type_id
  end

  # ── ISC-1257 — les éditions voisines suivent le mode ────────────────────────

  test "ISC-1257 — hors mode réunion, plus d'éditions voisines ni de « La dernière fois »" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry.update!(meeting_type: type)
    suivante = compose_entry("Semisto Day — hiver", 30.days.from_now)
    suivante.update!(meeting_type: type)

    assert_equal suivante, @entry.next_meeting(@participant)

    # De CE côté-ci : l'événement n'est plus une réunion, il n'a pas de lignée —
    # et « La dernière fois » de la suivante, qui se calcule sur `previous_meeting`,
    # ne trouve plus rien à raconter.
    @entry.set_meeting_mode!(false, @organisateur)
    assert_nil @entry.next_meeting(@participant)
    assert_nil MeetingRecap.for(entry: suivante.reload, viewer: @participant),
               "une édition sortie du mode réunion n'est plus « la dernière fois » de la suivante"

    # De l'AUTRE côté : le voisin sorti du mode réunion disparaît de la liste.
    @entry.set_meeting_mode!(true, @organisateur)
    suivante.designate_organizers!([ @organisateur.id ])
    suivante.set_meeting_mode!(false, @organisateur)
    assert_nil @entry.reload.next_meeting(@participant)
  end

  # ── ISC-1259 — les heures se pointent hors réunion, dès que c'est passé ─────

  test "ISC-1259 — le pointage collectif a deux régimes" do
    passe = compose_entry("Journée pépinière", 3.days.ago)
    passe.update!(ends_at: 3.days.ago + 4.hours)
    passe.designate_organizers!([ @organisateur.id ])

    # EN MODE RÉUNION : la règle d'aujourd'hui — passée et jamais démarrée, donc
    # le rattrapage est offert, donc le pointage l'est aussi.
    assert passe.group_timesheets_available?

    # HORS MODE RÉUNION : `meeting_past?` suffit, et c'est tout le point — il n'y
    # a plus de « Démarrer » sur lequel s'appuyer.
    passe.set_meeting_mode!(false, @organisateur)
    assert_not passe.can_record_past_meeting?, "le rattrapage n'existe pas hors mode réunion"
    assert passe.group_timesheets_available?, "un événement passé se pointe, réunion ou pas"
  end

  test "ISC-1259 — un événement hors mode réunion À VENIR n'ouvre pas le pointage" do
    @entry.set_meeting_mode!(false, @organisateur)
    assert_not @entry.meeting_past?
    assert_not @entry.group_timesheets_available?, "rien à pointer d'avance"
  end

  # ── ISC-1263 — l'aller-retour ne détruit RIEN ───────────────────────────────

  test "ISC-1263 — désactiver puis réactiver retrouve l'ODJ, le transcript et le compte rendu INTACTS" do
    premier = @entry.agenda_items.create!(kind: "point", title: "Budget", position: 0, duration_minutes: 30)
    second = @entry.agenda_items.create!(kind: "point", title: "Pépinière", position: 1)
    AgendaNote.write!(agenda_item: premier, user: @organisateur, html: "<p>Reste 400 €</p>")
    MeetingTranscript.deposer_json!(entry: @entry, by: @organisateur,
                                    contenu: [ { "speaker" => "A", "text" => "on commence" } ])
    @entry.start_meeting!(@organisateur)
    @entry.move_to_agenda_item!(premier, @organisateur)
    @entry.end_meeting!(@organisateur)
    @entry.write_minutes_by_hand!(@organisateur, "<p>Le compte rendu</p>")

    avant = {
      titres: @entry.agenda_items.ordered.pluck(:title),
      positions: @entry.agenda_items.ordered.pluck(:position),
      note: premier.reload.note.body.to_plain_text.strip,
      addressed: premier.addressed_at,
      transcript: @entry.meeting_transcript.lines,
      minutes: @entry.minutes.body.to_plain_text.strip,
      debut: @entry.meeting_started_at,
      fin: @entry.meeting_ended_at
    }

    @entry.set_meeting_mode!(false, @organisateur)
    assert_equal 2, @entry.reload.agenda_items.count, "rien n'est supprimé par la bascule"
    @entry.set_meeting_mode!(true, @organisateur)
    @entry.reload

    assert_equal avant[:titres], @entry.agenda_items.ordered.pluck(:title)
    assert_equal avant[:positions], @entry.agenda_items.ordered.pluck(:position)
    assert_equal avant[:note], premier.reload.note.body.to_plain_text.strip
    assert_equal avant[:addressed], premier.addressed_at
    assert_equal avant[:transcript], @entry.meeting_transcript.reload.lines
    assert_equal avant[:minutes], @entry.minutes.body.to_plain_text.strip
    assert_equal avant[:debut], @entry.meeting_started_at
    assert_equal avant[:fin], @entry.meeting_ended_at
    assert_equal second.id, @entry.agenda_items.ordered.last.id
  end

  test "meeting_data? dit s'il y a de la matière à masquer — c'est ce qui décide de la confirmation" do
    assert_not @entry.meeting_data?, "un événement nu ne demande aucune confirmation"

    @entry.agenda_items.create!(kind: "point", title: "Budget", position: 0)
    assert @entry.reload.meeting_data?
  end

  private

  def compose_entry(title, starts_at)
    Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at), title: title).recordable
  end
end
