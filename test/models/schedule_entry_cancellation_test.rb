require "test_helper"

# ISC-1038 (#1161) — ANNULER un événement sans le supprimer, AU MODÈLE.
#
# La porte est unique (`cancel!` / `reinstate!`) : l'écran, l'API et la console y
# passent tous. Ce banc tient donc les refus, le détachement d'une occurrence, la
# réciproque sur les gestes de réunion et les scopes — tout ce dont les trois
# portes héritent sans avoir à le redire.
class ScheduleEntryCancellationTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @user, access: "all_access")
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @autre)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
  end

  def compose(starts_at: 2.days.from_now, **attrs)
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, **attrs),
                       title: "Semisto Day — automne")
  end

  test "annuler pose l'horodatage, l'auteur et le motif ; rétablir les efface tous les trois" do
    entry = compose.recordable
    assert_not entry.cancelled?

    entry.cancel!(@user, reason: "Reporté au 12 octobre")
    assert entry.cancelled?
    assert_equal @user, entry.cancelled_by
    assert_equal "Reporté au 12 octobre", entry.cancellation_reason
    assert_in_delta Time.current, entry.cancelled_at, 5

    entry.reinstate!(@user)
    assert_not entry.reload.cancelled?
    assert_nil entry.cancelled_by
    assert_nil entry.cancellation_reason
  end

  test "le motif est facultatif, et un motif blanc ne s'écrit pas" do
    entry = compose.recordable
    entry.cancel!(@user, reason: "   ")
    assert entry.cancelled?
    assert_nil entry.cancellation_reason
  end

  test "annuler deux fois est refusé — l'état ne se repose pas" do
    entry = compose.recordable
    entry.cancel!(@user)
    erreur = assert_raises(ScheduleEntry::MeetingStateError) { entry.cancel!(@autre) }
    assert_match(/déjà annulé/, erreur.message)
    assert_equal @user, entry.reload.cancelled_by
  end

  test "rétablir un événement qui n'est pas annulé est refusé" do
    entry = compose.recordable
    assert_raises(ScheduleEntry::MeetingStateError) { entry.reinstate!(@user) }
  end

  test "une réunion EN COURS ne s'annule pas — on la termine" do
    entry = compose(starts_at: 1.hour.ago).recordable
    entry.designate_organizers!([ @user.id ])
    entry.start_meeting!(@user)
    assert_raises(ScheduleEntry::MeetingStateError) { entry.cancel!(@user) }
    assert_not entry.reload.cancelled?
  end

  test "une réunion TERMINÉE ne s'annule pas — elle a eu lieu" do
    entry = compose(starts_at: 2.hours.ago).recordable
    entry.designate_organizers!([ @user.id ])
    entry.start_meeting!(@user)
    entry.end_meeting!(@user)
    assert_raises(ScheduleEntry::MeetingStateError) { entry.cancel!(@user) }
  end

  test "un PARENT DE SÉRIE ne s'annule pas : on annule une occurrence, jamais la règle" do
    serie = compose(recurrence: "weekly", recurrence_role: "series").recordable
    erreur = assert_raises(ScheduleEntry::MeetingStateError) { serie.cancel!(@user) }
    assert_match(/série/, erreur.message)
  end

  test "une OCCURRENCE annulée se détache de sa série, pour survivre à requeue_instances" do
    serie = compose(recurrence: "weekly", recurrence_role: "series").recordable
    occurrence = Recording.compose!(
      bucket: @project, creator: @user, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 9.days.from_now, recurrence: "weekly",
                                    recurrence_role: "instance", series_id: serie.id),
      title: "Semisto Day — automne"
    ).recordable
    assert occurrence.instance?

    occurrence.cancel!(@user)
    assert occurrence.reload.standalone?
    assert_nil occurrence.series_id
    assert occurrence.cancelled?
  end

  test "sur un événement annulé, AUCUN geste de réunion ne passe" do
    entry = compose(starts_at: 2.hours.ago).recordable
    entry.designate_organizers!([ @user.id ])
    entry.cancel!(@user)

    assert_raises(ScheduleEntry::MeetingStateError) { entry.start_meeting!(@user) }
    assert_raises(ScheduleEntry::MeetingStateError) { entry.end_meeting!(@user) }
    assert_raises(ScheduleEntry::MeetingStateError) { entry.record_past_meeting!(@user) }
    assert_raises(ScheduleEntry::MeetingStateError) { entry.create_meeting_link!(@user) }
    # Et l'écriture de l'ODJ / du compte rendu se ferme avec eux : `actionable_by?`
    # est la porte unique des gestes, `organized_by?` reste la question d'identité.
    assert_not entry.actionable_by?(@user)
    assert_not entry.agenda_editable_by?(@user)
    assert entry.organized_by?(@user)
  end

  test "les scopes : ScheduleEntry.cancelled / .not_cancelled et la face spine" do
    vivant = compose.recordable
    annule = compose(starts_at: 3.days.from_now).recordable
    annule.cancel!(@user)

    assert_includes ScheduleEntry.cancelled, annule
    assert_not_includes ScheduleEntry.cancelled, vivant
    assert_includes ScheduleEntry.not_cancelled, vivant

    spine = Recording.without_cancelled_events
    assert_includes spine, vivant.recording
    assert_not_includes spine, annule.recording
    # Le filtre ne mord QUE sur les événements : les autres recordables passent.
    assert_includes spine, @schedule
  end

  test "annuler trace l'activité et prévient participants et organisateurs, moins l'acteur" do
    recording = compose
    entry = recording.recordable
    entry.designate_participants!([ @autre.id ])
    entry.designate_organizers!([ @user.id ])

    assert_difference -> { Notification.where(kind: "cancelled", recipient: @autre).count }, 1 do
      entry.cancel!(@user, reason: "Trop peu d'inscrits")
    end
    assert_equal 0, Notification.where(kind: "cancelled", recipient: @user).count
    assert Event.exists?(target: recording, action: "cancelled")
    trace = Event.where(target: recording, action: "cancelled").last
    assert_equal "Trop peu d'inscrits", trace.details["reason"]

    assert_difference -> { Notification.where(kind: "reinstated", recipient: @autre).count }, 1 do
      entry.reinstate!(@user)
    end
    assert Event.exists?(target: recording, action: "reinstated")
  end

  test "le kind `cancelled` est DIRECT : il traverse la portée « mentions seulement »" do
    recording = compose
    entry = recording.recordable
    @autre.update!(notification_scope: "mentions_only")
    entry.designate_participants!([ @autre.id ])

    assert_difference -> { Notification.where(kind: "cancelled", recipient: @autre).count }, 1 do
      entry.cancel!(@user)
    end
    # Le RÉTABLISSEMENT, lui, n'est pas direct : bonne nouvelle, pas interruption.
    assert_no_difference -> { Notification.where(kind: "reinstated", recipient: @autre).count } do
      entry.reinstate!(@user)
    end
  end

  # Bord : la corbeille et l'annulation sont deux états ORTHOGONAUX. Un
  # événement annulé puis jeté puis restauré revient annulé — sinon la
  # restauration ressusciterait une rencontre que tout le monde croit annulée.
  test "la corbeille et la restauration conservent l'état annulé" do
    recording = compose
    entry = recording.recordable
    entry.cancel!(@user, reason: "Reporté")

    recording.trash!
    recording.restore!
    assert entry.reload.cancelled?
    assert_equal "Reporté", entry.cancellation_reason
  end

  test "une édition annulée n'est ni « la dernière fois » ni la suivante" do
    type = MeetingType.create!(hub: @hub, name: "Semisto Day")
    passee = compose(starts_at: 10.days.ago).recordable
    passee.update!(meeting_type: type)
    courante = compose(starts_at: 1.day.from_now).recordable
    courante.update!(meeting_type: type)

    assert_equal passee, courante.previous_meeting(@user)
    passee.cancel!(@user)
    assert_nil courante.previous_meeting(@user)
    passee.reinstate!(@user)
    assert_equal passee, courante.previous_meeting(@user)
  end
end
