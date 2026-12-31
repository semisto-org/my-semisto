require "test_helper"

# Phase 12 T1 — les gardes de réunion AU MODÈLE (règle spine) : statut manuel
# réservé aux organisateurs (ISC-818/D9), type borné au hub porteur (ISC-810),
# éditions voisines du même type bornées à ce que le lecteur voit.
class ScheduleEntryMeetingTest < ActiveSupport::TestCase
  setup do
    @organisateur = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    # `all_access` : les tests de visibilité regardent un LECTEUR non-admin
    # (users(:two)) — le défaut invite_only lui cacherait tout le décor.
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @organisateur, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organisateur).root_recording
    @entry = compose_entry("Semisto Day — automne", 2.days.from_now)
    @entry.designate_organizers!([ @organisateur.id ])
  end

  # ── Statut manuel (ISC-818/D9) ───────────────────────────────────────────────

  test "l'état se dérive des deux horodatages" do
    assert @entry.meeting_upcoming?
    assert_not @entry.meeting_running?
    assert_not @entry.meeting_ended?

    @entry.start_meeting!(@organisateur)
    assert @entry.meeting_running?
    assert_not @entry.meeting_upcoming?

    @entry.end_meeting!(@organisateur)
    assert @entry.meeting_ended?
    assert_not @entry.meeting_running?
    assert @entry.meeting_started_at < @entry.meeting_ended_at
  end

  test "seul un organisateur démarre — le participant est refusé, rien ne bouge" do
    assert_raises(ScheduleEntry::NotOrganizerError) { @entry.start_meeting!(@participant) }
    assert_raises(ScheduleEntry::NotOrganizerError) { @entry.start_meeting!(nil) }
    assert_nil @entry.reload.meeting_started_at
  end

  test "seul un organisateur termine" do
    @entry.start_meeting!(@organisateur)
    assert_raises(ScheduleEntry::NotOrganizerError) { @entry.end_meeting!(@participant) }
    assert_nil @entry.reload.meeting_ended_at
  end

  test "démarrer deux fois est illégal" do
    @entry.start_meeting!(@organisateur)
    first = @entry.meeting_started_at
    assert_raises(ScheduleEntry::MeetingStateError) { @entry.start_meeting!(@organisateur) }
    assert_equal first, @entry.reload.meeting_started_at
  end

  test "terminer sans avoir démarré est illégal, terminer deux fois aussi" do
    assert_raises(ScheduleEntry::MeetingStateError) { @entry.end_meeting!(@organisateur) }

    @entry.start_meeting!(@organisateur)
    @entry.end_meeting!(@organisateur)
    assert_raises(ScheduleEntry::MeetingStateError) { @entry.end_meeting!(@organisateur) }
  end

  # ── Type de réunion (ISC-810/D1) ─────────────────────────────────────────────

  # 2026-11-27 (Michael) — un nom ne CRÉE plus de type : les types se gèrent
  # dans les Réglages du hub. Un nom connu le retrouve, casse comprise.
  test "un nom inconnu est refusé ; un nom connu retrouve le type, casse comprise" do
    assert_raises(ScheduleEntry::UnknownMeetingType) { @entry.assign_meeting_type!(name: "Semisto Day") }
    assert_equal 0, @hub.meeting_types.count

    type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry.assign_meeting_type!(name: "Semisto Day")
    assert_equal type, @entry.reload.meeting_type

    other = compose_entry("Semisto Day — hiver", 90.days.from_now).tap { |e| e.assign_meeting_type!(name: "semisto day") }
    assert_equal type, other.reload.meeting_type, "« semisto day » ne doit pas scinder la lignée des « Semisto Day »"
  end

  test "un id de type d'un AUTRE hub ne pose rien — l'isolation est au modèle" do
    intruder = hubs(:catalunya).meeting_types.create!(name: "Semisto Day")
    @entry.assign_meeting_type!(id: intruder.id)
    assert_nil @entry.reload.meeting_type_id
  end

  test "sans id ni nom, le type est retiré" do
    @hub.meeting_types.create!(name: "Semisto Day")
    @entry.assign_meeting_type!(name: "Semisto Day")
    @entry.assign_meeting_type!
    assert_nil @entry.reload.meeting_type_id
  end

  # ── Éditions voisines du même type (ISC-810) ─────────────────────────────────

  test "précédente et suivante du même type, par starts_at" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    summer = compose_entry("Semisto Day — été", 90.days.ago)
    winter = compose_entry("Semisto Day — hiver", 90.days.from_now)
    without_report = compose_entry("Chantier", 1.day.ago)
    [ @entry, summer, winter ].each { |e| e.update!(meeting_type: type) }

    assert_equal summer, @entry.previous_meeting(@participant)
    assert_equal winter, @entry.next_meeting(@participant)
    assert_equal @entry, summer.next_meeting(@participant)
    assert_nil winter.next_meeting(@participant)
    assert_nil without_report.previous_meeting(@participant), "sans type, pas de voisines"
  end

  test "les voisines respectent les accès du LECTEUR — un projet fermé ne fuit pas" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry.update!(meeting_type: type)

    private = Project.create!(hub: @hub, name: "Comité restreint", kind: "circle",
                            creator: @organisateur, access: "invite_only")
    agenda_private = private.install_tool!(kind: "schedule", name: "Agenda", creator: @organisateur).root_recording
    hidden = Recording.compose!(bucket: private, creator: @organisateur, parent: agenda_private,
                                recordable: ScheduleEntry.new(starts_at: 30.days.from_now),
                                title: "Semisto Day — comité").recordable
    hidden.update!(meeting_type: type)

    # users(:two) n'est pas membre du projet fermé : l'édition n'existe pas pour lui.
    assert_nil @entry.next_meeting(@participant)
    # users(:one), admin du hub, la voit.
    assert_equal hidden, @entry.next_meeting(@organisateur)
  end

  test "les instances d'une série récurrente héritent du type — la lignée ne se rompt pas" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    series = Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                               recordable: ScheduleEntry.new(starts_at: 1.day.from_now, meeting_type: type,
                                                             recurrence: "monthly", recurrence_role: "series"),
                               title: "Semisto Day").recordable
    RecurrenceExpander.expand!(series, until_date: 3.months.from_now.to_date)

    instances = series.series_instances
    assert instances.any?, "la série doit avoir matérialisé des occurrences"
    assert instances.all? { |i| i.meeting_type_id == type.id }
  end

  test "une édition à la corbeille disparaît des voisines" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry.update!(meeting_type: type)
    future = compose_entry("Semisto Day — hiver", 30.days.from_now)
    future.update!(meeting_type: type)

    assert_equal future, @entry.next_meeting(@participant)
    future.recording.trash!
    assert_nil @entry.next_meeting(@participant)
  end

  private

  def compose_entry(title, starts_at)
    Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at), title: title).recordable
  end
end
